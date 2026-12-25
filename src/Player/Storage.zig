aggregate: Aggregate,

const Storage = @This();

const std = @import("std");
const Io = std.Io;
const assert = std.debug.assert;
const IntFittingRange = std.math.IntFittingRange;
const hasUniqueRepresentation = std.meta.hasUniqueRepresentation;

const roze = @import("../roze.zig");
const Player = roze.Player;

pub const version: u32 = 3;

pub const init: Storage = .{
    .aggregate = .{
        .character_team = .{
            .slots = @splat(.none),
        },
        .game_time = .{
            .weather_index = @intCast(GameTime.WeatherIndexer.indexOf(.rainy)),
            .minutes = 21 * 60,
        },
        .savepoint = .{
            .id = Player.default_savepoint_id,
        },
    },
};

pub const Header = extern struct {
    file_version: u32,

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }
};

pub const Aggregate = extern struct {
    savepoint: Savepoint,
    character_team: CharacterTeam,
    game_time: GameTime,
    _: u32 = 0,

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }
};

pub const CharacterTeam = extern struct {
    slots: [Player.CharacterTeam.slot_count]Slot,

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }

    pub const Slot = enum(u32) {
        none = 0,
        _,

        pub fn characterId(slot: Slot) ?u32 {
            return switch (slot) {
                .none => null,
                else => @backingInt(slot),
            };
        }

        pub fn fromCharacterId(id: u32) Slot {
            assert(id != 0);
            return @fromBackingInt(id);
        }
    };
};

pub const GameTime = bitpack struct(u32) {
    weather_index: IntFittingRange(0, WeatherIndexer.count),
    minutes: IntFittingRange(0, Player.GameTime.minutes_in_day),
    _: u18 = 0,

    pub const WeatherIndexer = std.enums.EnumIndexer(Player.GameTime.Weather);
};

pub const Savepoint = extern struct {
    id: u64,

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }
};

pub const LoadDiagnostics = union(enum) {
    file_read: Io.File.Reader.Error,
    version_mismatch: u32,
    early_eos: void,

    const Tag = @typeInfo(LoadDiagnostics).@"union".tag_type.?;

    const Error = Io.Cancelable || error{BadSaveFile};

    fn readFailed(
        diag: *LoadDiagnostics,
        interface_err: Io.Reader.Error,
        file_err: ?Io.File.Reader.Error,
    ) Error {
        switch (interface_err) {
            error.EndOfStream => {
                diag.* = .early_eos;
                return error.BadSaveFile;
            },
            error.ReadFailed => switch (file_err.?) {
                error.Canceled => |e| return e,
                else => |e| {
                    diag.* = .{ .file_read = e };
                    return error.BadSaveFile;
                },
            },
        }
    }

    fn earlyEos(diag: *LoadDiagnostics) Error {
        diag.* = .early_eos;
        return error.BadSaveFile;
    }

    fn unexpectedVersion(diag: *LoadDiagnostics, got: u32) Error {
        diag.* = .{ .version_mismatch = got };
        return error.BadSaveFile;
    }

    pub fn format(diag: *const LoadDiagnostics, writer: *Io.Writer) Io.Writer.Error!void {
        switch (diag.*) {
            .file_read => |e| try writer.print("file read failed: {t}", .{e}),
            .version_mismatch => |file_version| try writer.print(
                "file version mismatch (expected: {d}, got: {d})",
                .{ version, file_version },
            ),
            .early_eos => try writer.print("early end of stream", .{}),
        }
    }
};

pub const LoadError = Io.Cancelable || error{BadSaveFile};

pub fn load(
    storage: *Storage,
    diag: *LoadDiagnostics,
    file_reader: *Io.File.Reader,
) LoadError!void {
    var header: Header = undefined;
    file_reader.interface.readSliceAll(@ptrCast(&header)) catch |err|
        return diag.readFailed(err, file_reader.err);

    if (header.file_version != version) return diag.unexpectedVersion(header.file_version);

    var vecs_buffer: [2][]u8 = undefined;
    const vec = storage.toVec(&vecs_buffer, null);
    file_reader.interface.readVecAll(vec) catch |err|
        return diag.readFailed(err, file_reader.err);
}

pub const SaveDiagnostics = union(enum) {
    file_create: Io.Dir.CreateFileAtomicError,
    file_replace: Io.File.Atomic.ReplaceError,
    file_write: Io.File.Writer.Error,

    const Tag = @typeInfo(SaveDiagnostics).@"union".tag_type.?;

    const Error = Io.Cancelable || error{FileSystemFailure};

    fn fail(
        diag: *SaveDiagnostics,
        comptime tag: Tag,
        err: @FieldType(SaveDiagnostics, @tagName(tag)),
    ) Error {
        switch (err) {
            error.Canceled => |e| return e,
            else => |e| {
                diag.* = @unionInit(SaveDiagnostics, @tagName(tag), e);
                return error.FileSystemFailure;
            },
        }
    }

    pub fn format(diag: *const SaveDiagnostics, writer: *Io.Writer) Io.Writer.Error!void {
        switch (diag.*) {
            .file_create => |e| try writer.print("file creation failed: {t}", .{e}),
            .file_replace => |e| try writer.print("file replacement failed: {t}", .{e}),
            .file_write => |e| try writer.print("file write failed: {t}", .{e}),
        }
    }
};

pub const SaveError = Io.Cancelable || error{FileSystemFailure};

pub fn saveToFile(
    storage: *Storage,
    io: Io,
    diag: *SaveDiagnostics,
    dir: Io.Dir,
    sub_path: []const u8,
) SaveError!void {
    var af = dir.createFileAtomic(io, sub_path, .{
        .replace = true,
    }) catch |err| return diag.fail(.file_create, err);
    defer af.deinit(io);

    var file_write_buffer: [4096]u8 = undefined;
    var file_writer = af.file.writer(io, &file_write_buffer);

    var vecs_buffer: [2][]u8 = undefined;
    var header: Header = .{
        .file_version = version,
    };
    const vec: [][]const u8 = @ptrCast(storage.toVec(&vecs_buffer, &header));

    file_writer.interface.writeVecAll(vec) catch |err| switch (err) {
        error.WriteFailed => return diag.fail(.file_write, file_writer.err.?),
    };
    file_writer.interface.flush() catch |err| switch (err) {
        error.WriteFailed => return diag.fail(.file_write, file_writer.err.?),
    };
    af.replace(io) catch |err| return diag.fail(.file_replace, err);
}

fn toVec(storage: *Storage, vecs_buffer: *[2][]u8, header_maybe: ?*Header) [][]u8 {
    var vecs: std.ArrayList([]u8) = .initBuffer(vecs_buffer);
    if (header_maybe) |header| vecs.appendAssumeCapacity(@ptrCast(header));
    vecs.appendAssumeCapacity(@ptrCast(&storage.aggregate));

    return vecs.items;
}
