const builtin = @import("builtin");
const native_os = builtin.target.os.tag;

const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const process = std.process;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const IpAddress = std.Io.net.IpAddress;
const log = std.log.scoped(.@"roze-serve");

const roze = @import("roze");
const diag = roze.diag;

const sdk = @import("serve/sdk.zig");
const dir = @import("serve/dir.zig");
const scene = @import("serve/scene.zig");

const default_sdk_listen_address = IpAddress.parseLiteral("127.0.0.1:30001") catch unreachable;
const default_dir_listen_address = IpAddress.parseLiteral("127.0.0.1:30002") catch unreachable;
const default_scene_listen_address = IpAddress.parseLiteral("127.0.0.1:30150") catch unreachable;
const default_storage_path = "roze-storage";
const sdk_storage_file_name = "sdk_accounts.bin";
const default_world_id: u32 = 1337;
const player_storage_dir_name = "players";

fn fatal(comptime fmt: []const u8, args: anytype) noreturn {
    log.err(fmt, args);
    process.exit(1);
}

fn usage(io: Io) noreturn {
    Io.File.stdout().writeStreamingAll(io, std.fmt.comptimePrint(
        \\Usage: roze serve [options]
        \\
        \\Options:
        \\  --help, -h       Print this help and exit
        \\  --storage-dir    Path to directory for persistent storage (default: {q})
        \\  --sdk-address    TCP listen address of the SDK service (default: {qf})
        \\  --dir-address    TCP listen address of the dir service (default: {qf})
        \\  --scene-address  TCP listen address of the scene service (default: {qf})
        \\
    , .{
        default_storage_path,
        default_sdk_listen_address,
        default_dir_listen_address,
        default_scene_listen_address,
    })) catch {};
    process.exit(1);
}

pub fn serve(io: Io, gpa: Allocator, args_without_command: []const []const u8) !void {
    var sdk_listen_address = default_sdk_listen_address;
    var dir_listen_address = default_dir_listen_address;
    var scene_listen_address = default_scene_listen_address;
    var storage_path: []const u8 = default_storage_path;

    for (args_without_command) |arg| {
        if (mem.cutPrefix(u8, arg, "--sdk-address=")) |string| {
            sdk_listen_address = IpAddress.parseLiteral(string) catch
                fatal("invalid --sdk-address {q}", .{string});
        } else if (mem.cutPrefix(u8, arg, "--dir-address=")) |string| {
            dir_listen_address = IpAddress.parseLiteral(string) catch
                fatal("invalid --dir-address {q}", .{string});
        } else if (mem.cutPrefix(u8, arg, "--scene-address=")) |string| {
            scene_listen_address = IpAddress.parseLiteral(string) catch
                fatal("invalid --scene-address {q}", .{string});
        } else if (mem.cutPrefix(u8, arg, "--storage-dir=")) |string| {
            storage_path = string;
        } else {
            if (!mem.eql(u8, arg, "-h") and !mem.eql(u8, arg, "--help"))
                log.err("unrecognized argument: {q}", .{arg});
            usage(io);
        }
    }

    const scene_listen_address_ip4 = switch (scene_listen_address) {
        .ip4 => |ip4| ip4,
        .ip6 => |ip6| Io.net.Ip4Address.fromIp6(ip6) orelse
            fatal("--scene-address does not support ipv6-exclusive addresses", .{}),
    };

    const storage_dir = Io.Dir.createDirPathOpen(.cwd(), io, storage_path, .{}) catch |err|
        fatal(
            "failed to create or open directory {q} for persistent storage ({t})",
            .{ storage_path, err },
        );
    defer storage_dir.close(io);

    const players_dir = storage_dir.createDirPathOpen(io, player_storage_dir_name, .{}) catch |err|
        fatal(
            "failed to create or open player storage subdirectory ({t})",
            .{err},
        );
    defer players_dir.close(io);

    var account_storage: roze.Account.Storage = if (storage_dir.openFile(
        io,
        sdk_storage_file_name,
        .{ .allow_directory = false },
    )) |file| load: {
        defer file.close(io);
        var load_diag: roze.Account.Storage.LoadDiagnostics = undefined;
        const map = roze.Account.Storage.loadMap(io, gpa, file, &load_diag) catch |err|
            switch (err) {
                error.Canceled => |e| return e,
                error.OutOfMemory => |e| return e,
                error.FileSystemFailure => fatal(
                    "failed to load account storage: {f}",
                    .{load_diag},
                ),
            };
        break :load .{
            .map = map,
            .mutex = .init,
            .dir = storage_dir,
            .sub_path = sdk_storage_file_name,
        };
    } else |err| err: switch (err) {
        error.FileNotFound => break :err .{
            .map = .empty,
            .mutex = .init,
            .dir = storage_dir,
            .sub_path = sdk_storage_file_name,
        },
        else => |e| fatal("failed to open account storage file: {t}", .{e}),
    };
    defer {
        assert(account_storage.mutex.tryLock());
        account_storage.deinit(gpa);
    }

    try printSplash(io);

    var select: std.Io.Select(union(enum) {
        sdk: sdk.RunError!noreturn,
        dir: dir.RunError!noreturn,
        scene: scene.RunError!noreturn,
        monitor: Io.Cancelable!void,
        shutdown: void,
    }) = .init(io, &.{});
    defer select.cancelDiscard();

    try select.concurrent(.sdk, sdk.run, .{ io, gpa, .{
        .address = sdk_listen_address,
        .storage = &account_storage,
    } });

    try select.concurrent(.dir, dir.run, .{ io, gpa, .{
        .address = dir_listen_address,
        .world_id = default_world_id,
        .scene_address = scene_listen_address_ip4,
    } });

    try select.concurrent(.scene, scene.run, .{ io, gpa, .{
        .address = scene_listen_address,
        .sdk_account_storage = &account_storage,
        .world_id = default_world_id,
        .player_storage_dir = players_dir,
    } });

    try select.concurrent(.monitor, diag.monitor, .{io});
    try select.concurrent(.shutdown, shutdown.wait, .{io});

    switch (try select.await()) {
        .sdk => |result| result catch |err| switch (err) {
            error.Canceled => unreachable,
            error.AlreadyReported => process.exit(1),
        },
        .dir => |result| result catch |err| switch (err) {
            error.Canceled => unreachable,
            error.AlreadyReported => process.exit(1),
        },
        .scene => |result| result catch |err| switch (err) {
            error.Canceled => unreachable,
            error.AlreadyReported => process.exit(1),
        },
        .monitor => |result| result catch |err| switch (err) {
            error.Canceled => unreachable,
        },
        .shutdown => log.info("shutting down...", .{}),
    }
}

const icon_lines: []const []const u8 = &.{
    \\   /_-_\    
    ,
    \\  /  /  \   
    ,
    \\  \__\__/   
    ,
    \\  __ | __   
    ,
    \\  \_\|/_/   
    ,
    \\     |      
    ,
};

const icon_colors: []const Io.Terminal.Color = &.{
    .red,
    .red,
    .red,
    .bright_green,
    .bright_green,
    .bright_green,
};

const text_lines: []const []const u8 = &.{
    \\    ____
    ,
    \\   / __ \____  ____  ___
    ,
    \\  / /_/ / __ \/_  / / _ \
    ,
    \\ / _, _/ /_/ / / /_/  __/
    ,
    \\/_/ |_|\____/ /___/\___/
    ,
    \\
    ,
};

fn printSplash(io: Io) !void {
    var stderr_buffer: [256]u8 = undefined;
    var stderr_writer: Io.File.Writer = .initStreaming(.stderr(), io, &stderr_buffer);
    const term: Io.Terminal = .{
        .writer = &stderr_writer.interface,
        .mode = try .detect(io, .stderr(), false, false),
        .style = .reset,
    };

    for (icon_lines, icon_colors, text_lines) |icon_line, icon_color, text_line| {
        try term.setColor(icon_color);
        try term.writer.writeAll(icon_line);
        try term.setColor(.reset);
        try term.writer.writeAll(text_line);
        try term.writer.writeByte('\n');
    }
    try term.writer.flush();
}

const shutdown = struct {
    var global_io: Io = undefined;
    var event: Io.Event = .unset;

    fn wait(io: Io) void {
        setup(io);
        event.waitUncancelable(io);
    }

    fn setup(io: Io) void {
        global_io = io;

        switch (native_os) {
            .windows => setupWindows(),
            else => setupPosix(),
        }
    }

    fn setupPosix() void {
        const rc = std.posix.system.sigaction(.INT, &.{
            .handler = .{ .handler = posixSigIntHandler },
            .mask = std.mem.zeroes(@FieldType(std.posix.system.Sigaction, "mask")),
            .flags = 0,
        }, null);

        switch (std.posix.errno(rc)) {
            .SUCCESS => {},
            else => |err| fatal(
                \\couldn't setup shutdown handler
                \\sigaction errno={t}
                \\
            , .{err}),
        }
    }

    fn posixSigIntHandler(_: std.posix.SIG) callconv(.c) void {
        event.set(global_io);
    }

    extern "kernel32" fn SetConsoleCtrlHandler(
        *const fn (std.os.windows.DWORD) callconv(.winapi) std.os.windows.BOOL,
        std.os.windows.BOOL,
    ) callconv(.winapi) std.os.windows.BOOL;

    fn setupWindows() void {
        if (SetConsoleCtrlHandler(windowsCtrlHandler, .TRUE).toBool()) return;
        fatal("SetConsoleCtrlHandler failed: {t}", .{std.os.windows.GetLastError()});
    }

    fn windowsCtrlHandler(_: std.os.windows.DWORD) callconv(.winapi) std.os.windows.BOOL {
        event.set(global_io);
        return .TRUE;
    }
};
