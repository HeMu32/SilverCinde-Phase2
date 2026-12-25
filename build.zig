// roze-phase2 build script — a fork of roze: https://git.xeondev.com/roze/roze
// As a fork of roze this project is by design required to be used together with
// bloom (client-side patch/proxy): https://git.xeondev.com/roze/bloom
// 本项目是 roze 的 fork，按设计必须搭配 bloom 使用（bloom 不在本仓库内）。

const builtin = @import("builtin");
const std = @import("std");
const mem = std.mem;
const Build = std.Build;

const zig_version: std.SemanticVersion = .{
    .major = 0,
    .minor = 18,
    .patch = 0,
};

comptime {
    const zig_version_equal =
        zig_version.major == builtin.zig_version.major and
        zig_version.minor == builtin.zig_version.minor and
        zig_version.patch == builtin.zig_version.patch;

    if (!zig_version_equal) @compileError(std.fmt.comptimePrint(
        "unsupported zig version: expected {f}, found {f}",
        .{ zig_version, builtin.zig_version },
    ));
}

const build_version: std.SemanticVersion = .{
    .major = 0,
    .minor = 1,
    .patch = 0,
};

pub fn build(b: *Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const roze_module = b.addModule("roze", .{
        .root_source_file = b.path("src/roze.zig"),
        .target = target,
        .optimize = optimize,
    });
    importFile(roze_module, "roze_generated", try compileProto(b));
    importFile(roze_module, "pak_keys", b.path("assets/pak_keys.zon"));
    try addTablesAsImports(b, roze_module);

    const exe = b.addExecutable(.{
        .name = "roze",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "roze", .module = roze_module },
            },
        }),
    });
    importFile(exe.root_module, "queryversionres.json", b.path("assets/queryversionres.json"));
    b.installArtifact(exe);

    const exe_options = b.addOptions();
    const version_string = collectVersionStringFromGit(b);
    exe_options.addOption([]const u8, "version", version_string);
    exe.root_module.addOptions("build_options", exe_options);

    const run_exe = b.addRunArtifact(exe);
    run_exe.addArg("serve");
    run_exe.addPassthruArgs();
    b.step("serve", "Start the server").dependOn(&run_exe.step);

    const tests = b.addTest(.{ .root_module = roze_module });
    b.step("test", "Run the roze module tests").dependOn(&b.addRunArtifact(tests).step);
}

fn compileProto(b: *Build) !Build.LazyPath {
    const compiler = b.addExecutable(.{
        .name = "roze-compile-proto",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/compile-proto.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });
    const run = b.addRunArtifact(compiler);
    run.expectExitCode(0);

    const proto_path = b.path("proto");
    b.dependOnDirectoryContents(proto_path);

    const proto_dir = try b.package.root.openDir(b.graph.io, "proto", .{ .iterate = true });
    defer proto_dir.close(b.graph.io);

    var proto_dir_entries = proto_dir.iterateAssumeFirstIteration();
    while (try proto_dir_entries.next(b.graph.io)) |entry| {
        if (entry.kind != .file) continue;
        run.addFileArg2(proto_path.path(b, entry.name), .{});
    }

    return run.captureStdOut(.{ .basename = "proto.gen.zig" });
}

fn addTablesAsImports(b: *Build, module: *Build.Module) !void {
    const tables_path = b.path("assets/tables");
    b.dependOnDirectoryContents(tables_path);

    const tables_dir = try b.package.root.openDir(b.graph.io, "assets/tables", .{ .iterate = true });
    defer tables_dir.close(b.graph.io);

    var tables_entries = tables_dir.iterateAssumeFirstIteration();
    while (try tables_entries.next(b.graph.io)) |table_entry| {
        if (table_entry.kind != .file) continue;

        const import_name = std.Io.Dir.path.stem(table_entry.name);
        importFile(module, import_name, tables_path.path(b, table_entry.name));
    }
}

fn importFile(module: *Build.Module, name: []const u8, path: Build.LazyPath) void {
    module.addAnonymousImport(name, .{ .root_source_file = path });
}

fn collectVersionStringFromGit(b: *Build) []const u8 {
    const version_string = b.fmt(
        "{d}.{d}.{d}",
        .{ build_version.major, build_version.minor, build_version.patch },
    );

    b.package.root.access(b.graph.io, ".git/logs/HEAD", .{ .read = true }) catch
        return version_string;

    b.dependOnFileMetadata(b.path(".git/logs/HEAD"));

    var code: u8 = undefined;
    const commit_height_untrimmed = b.runAllowFail(&[_][]const u8{
        "git",
        "-C", b.fmt("{f}", .{b.package.root}), // affects the --git-dir argument
        "--git-dir", ".git", // affected by the -C argument
        "rev-list", "--count", "HEAD", //
    }, &code, .ignore) catch return version_string;
    const commit_height = mem.trim(u8, commit_height_untrimmed, "\n\r");

    const commit_hash_untrimmed = b.runAllowFail(&[_][]const u8{
        "git",
        "-C", b.fmt("{f}", .{b.package.root}), // affects the --git-dir argument
        "--git-dir", ".git", // affected by the -C argument
        "rev-parse", "--short", "HEAD", //
    }, &code, .ignore) catch return version_string;
    const commit_hash = mem.trim(u8, commit_hash_untrimmed, "\n\r");

    return b.fmt("{s}-dev.{s}+{s}", .{ version_string, commit_height, commit_hash });
}
