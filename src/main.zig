//! roze-phase2 — Phase-2-only Cinderella Boss debug server for Silver Palace.
//!
//! This repository is a fork of roze (the open-source local Silver Palace server
//! emulator): https://git.xeondev.com/roze/roze
//! As a fork of roze, it is by design required to be used together with bloom,
//! the client-side patch/proxy: https://git.xeondev.com/roze/bloom
//! bloom is not included here; obtain and install it from its upstream repository.
//!
//! 本项目是 roze 的 fork（roze 源头仓库：https://git.xeondev.com/roze/roze）。
//! 作为 roze 的 fork，本项目按设计必须搭配 bloom（客户端补丁/代理，
//! 源头仓库：https://git.xeondev.com/roze/bloom）使用；仅启动本服务端不够。
//! 本仓库只负责服务端，不分发 bloom、游戏客户端或任何官方资源。
//! 唯一目的：让客户端直接进入并服务灰姑娘 Boss 战的第二阶段（战场 107）。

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
