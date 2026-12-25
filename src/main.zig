const builtin = @import("builtin");
const runtime_safety = builtin.optimize.runtimeSafety();

const std = @import("std");
const mem = std.mem;
const process = std.process;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const IpAddress = std.Io.net.IpAddress;

const build_options = @import("build_options");

const roze = @import("roze");

/// Timestamped logging for the phase2 workaround build (UTC+8).
pub const std_options: std.Options = .{
    .logFn = roze.diag.logFn,
};

var safe_allocator_instance: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});

const Command = enum {
    serve,
    version,
};

fn usage(io: std.Io) noreturn {
    std.Io.File.stdout().writeStreamingAll(io,
        \\Usage: roze [command] [options]
        \\
        \\Commands
        \\  serve    Start the server (default)
        \\  version  Print version number and exit
        \\
        \\General Options
        \\  --help, -h   Print command-specific information
        \\
    ) catch {};
    process.exit(1);
}

pub fn main(init: process.Init.Minimal) !void {
    const gpa = if (runtime_safety) safe_allocator_instance.allocator() else std.heap.smp_allocator;
    defer if (runtime_safety) {
        _ = safe_allocator_instance.deinit();
    };

    var threaded: std.Io.Threaded = .init(gpa, .{
        .argv0 = .init(init.args),
        .environ = init.environ,
    });
    defer threaded.deinit();
    const io = threaded.io();

    var arena_instance: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena_instance.deinit();
    const arena = arena_instance.allocator();
    const args_slice = try init.args.toSlice(arena);
    var command: Command = .serve;
    if (args_slice.len >= 2) {
        const arg = args_slice[1];
        command = std.meta.stringToEnum(Command, arg) orelse {
            if (!mem.eql(u8, arg, "-h") and !mem.eql(u8, arg, "--help"))
                std.log.err("unrecognized command: {q}", .{arg});
            usage(io);
        };
    }

    const args_without_command = args_slice[@min(args_slice.len, 2)..];
    switch (command) {
        .serve => try @import("main/serve.zig").serve(io, gpa, args_without_command),
        .version => {
            std.Io.File.stdout().writeStreamingAll(io, build_options.version ++ "\n") catch {};
            process.exit(0);
        },
    }
}
