uid: Uid,
username: Username,
password_hash: PasswordHash,
token: Token,

const Account = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Random = std.Random;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const bcrypt = std.crypto.pwhash.bcrypt;
const hasUniqueRepresentation = std.meta.hasUniqueRepresentation;

pub const Uid = enum(u32) {
    _,

    fn fromIndex(index: u32) Uid {
        assert(index != std.math.maxInt(u32));
        return @fromBackingInt(index + 1);
    }

    fn toIndex(uid: Uid) u32 {
        const uid_int: u32 = @backingInt(uid);
        assert(uid_int != 0);
        return uid_int - 1;
    }

    pub const ToStringBuffer = [10]u8;

    pub fn toString(uid: Uid, buffer: *ToStringBuffer) []const u8 {
        return mem.print(buffer, "{d}", .{@backingInt(uid)}) catch |err| switch (err) {
            error.NoSpaceLeft => unreachable,
        };
    }

    pub fn fromString(string: []const u8) ?Uid {
        const int = std.fmt.parseInt(u32, string, 10) catch return null;
        if (int == 0) return null;
        return @fromBackingInt(int);
    }
};

pub const Username = extern struct {
    /// Values shorter than length_max are zero-terminated.
    /// A value of length_max bytes has no terminator.
    bytes: [length_max]u8,

    const length_max = 32;

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }

    fn fromSlice(slice: []const u8) ?Username {
        if (slice.len == 0 or slice.len > length_max) return null;

        var result: Username = .{ .bytes = @splat(0) };
        @memcpy(result.bytes[0..slice.len], slice);
        return result;
    }

    fn toSlice(username: *const Username) []const u8 {
        const len = mem.findScalar(u8, &username.bytes, 0) orelse username.len;
        return username.bytes[0..len];
    }
};

pub const Token = extern struct {
    chars: [length]u8,

    const length = 64;

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }

    fn random(io: Io) Token {
        var io_source: Random.IoSource = .{ .io = io };
        const rng = io_source.interface();

        var result: Token = .{ .chars = undefined };
        for (&result.chars) |*char| {
            char.* = rng.intRangeAtMost(u8, 'A', 'Z');
        }
        return result;
    }

    pub fn eql(token: *const Token, string: []const u8) bool {
        return mem.eql(u8, &token.chars, string);
    }

    pub const WithUidBuffer = [length + 10 + 1]u8;

    pub fn withUid(token: *const Token, buffer: *WithUidBuffer, uid: Uid) []const u8 {
        return mem.print(buffer, "{d}-{s}", .{ uid, &token.chars }) catch |err| switch (err) {
            error.NoSpaceLeft => unreachable,
        };
    }

    pub const WithUid = struct {
        uid: Uid,
        token: Token,

        pub fn parse(string: []const u8) ?WithUid {
            const uid_string, const token_string = mem.cutScalar(u8, string, '-') orelse
                return null;
            const uid = Uid.fromString(uid_string) orelse return null;
            if (token_string.len != Token.length) return null;
            const token: Token = .{ .chars = token_string[0..Token.length].* };
            return .{ .uid = uid, .token = token };
        }
    };
};

const PasswordHash = extern struct {
    string: [length]u8,

    const length = 67;

    comptime {
        assert(hasUniqueRepresentation(@This()));
    }

    const HashError = error{HashFailed};

    fn hash(io: Io, password: []const u8) HashError!PasswordHash {
        var ph: PasswordHash = undefined;
        _ = bcrypt.strHash(password, .{
            .encoding = .phc,
            .params = .owasp,
        }, &ph.string, io) catch return error.HashFailed;

        return ph;
    }

    fn eql(ph: *const PasswordHash, plain: []const u8) bool {
        bcrypt.strVerify(&ph.string, plain, .{
            .silently_truncate_password = false,
        }) catch return false;

        return true;
    }
};

pub const Storage = struct {
    /// Guarded by "mutex".
    map: Map,
    /// Guards "map".
    mutex: Io.Mutex,
    /// Directory containing save file.
    dir: Io.Dir,
    /// Save file path, relative to `dir`.
    sub_path: []const u8,

    const Map = std.array_hash_map.Auto(Username, Credentials);

    const size_of_entry = @sizeOf(Credentials) + @sizeOf(Username);

    pub const InitError = Io.Cancelable || Allocator.Error || error{
        /// Check `diag` for more info.
        FileSystemFailure,
    };

    pub const LoadDiagnostics = union(enum) {
        file_stat: Io.File.StatError,
        file_read: Io.File.Reader.Error,
        file_size_invalid: usize,
        early_eos: void,

        const Tag = @typeInfo(LoadDiagnostics).@"union".tag_type.?;

        const Error = Io.Cancelable || error{FileSystemFailure};

        fn fail(
            diag: *LoadDiagnostics,
            comptime tag: Tag,
            err: @FieldType(LoadDiagnostics, @tagName(tag)),
        ) Error {
            switch (tag) {
                .file_size_invalid, .early_eos => {
                    diag.* = @unionInit(LoadDiagnostics, @tagName(tag), err);
                    return error.FileSystemFailure;
                },
                .file_stat, .file_read => {
                    switch (err) {
                        error.Canceled => |e| return e,
                        else => |e| {
                            diag.* = @unionInit(LoadDiagnostics, @tagName(tag), e);
                            return error.FileSystemFailure;
                        },
                    }
                },
            }
        }

        pub fn format(diag: *const LoadDiagnostics, writer: *Io.Writer) Io.Writer.Error!void {
            switch (diag.*) {
                .file_stat => |e| try writer.print("file stat failed: {t}", .{e}),
                .file_read => |e| try writer.print("file read failed: {t}", .{e}),
                .file_size_invalid => |size| try writer.print("bad file size: {d}", .{size}),
                .early_eos => try writer.print("early end of stream", .{}),
            }
        }
    };

    pub fn deinit(storage: *Storage, gpa: Allocator) void {
        storage.map.deinit(gpa);
    }

    pub fn loadMap(
        io: Io,
        gpa: Allocator,
        file: Io.File,
        diag: *LoadDiagnostics,
    ) InitError!Map {
        const length = file.length(io) catch |err| return diag.fail(.file_stat, err);
        if (length % size_of_entry != 0) return diag.fail(.file_size_invalid, length);

        const count = @divExact(length, size_of_entry);
        var map: Map = .empty;
        defer map.deinit(gpa);
        try map.ensureTotalCapacity(gpa, count);
        map.entries.len = count;

        var file_read_buffer: [4096]u8 = undefined;
        var file_reader = file.reader(io, &file_read_buffer);

        var vec: [2][]u8 = mapToVec(&map);
        file_reader.interface.readVecAll(&vec) catch |err| return switch (err) {
            error.EndOfStream => diag.fail(.early_eos, {}),
            error.ReadFailed => diag.fail(.file_read, file_reader.err.?),
        };
        try map.reIndex(gpa);
        return map.move();
    }

    const Credentials = extern struct {
        password_hash: PasswordHash,
        token: Token,
    };

    pub const GetOrAddOptions = struct {
        username: []const u8,
        password: []const u8,
        save_diagnostics: *SaveDiagnostics,
    };

    pub const GetOrAddError = Io.Cancelable || Allocator.Error || SaveError || error{
        CredentialsInvalid,
        PasswordMismatch,
        Unexpected,
    };

    /// Gets or creates an account with specified `username`.
    /// Upon failure, the `storage` remains in a valid state.
    pub fn getOrAdd(
        storage: *Storage,
        io: Io,
        gpa: Allocator,
        options: GetOrAddOptions,
    ) GetOrAddError!Account {
        try storage.mutex.lock(io);
        defer storage.mutex.unlock(io);

        const username = Username.fromSlice(options.username) orelse
            return error.CredentialsInvalid;

        const index = if (storage.map.getIndex(username)) |index| existing: {
            if (!storage.map.values()[index].password_hash.eql(options.password))
                return error.PasswordMismatch;
            break :existing index;
        } else create: {
            const index = try storage.addLocked(io, gpa, username, options.password);
            storage.save(io, options.save_diagnostics) catch |err| {
                storage.map.swapRemoveAt(index);
                return err;
            };
            break :create index;
        };

        const credentials = storage.map.values()[index];
        return .{
            .uid = .fromIndex(@intCast(index)),
            .username = username,
            .password_hash = credentials.password_hash,
            .token = credentials.token,
        };
    }

    pub fn getByUid(storage: *Storage, io: Io, uid: Uid) Io.Cancelable!?Account {
        try storage.mutex.lock(io);
        defer storage.mutex.unlock(io);

        const index = uid.toIndex();
        if (index >= storage.map.count()) return null;

        const username = storage.map.keys()[index];
        const credentials = storage.map.values()[index];
        return .{
            .uid = uid,
            .username = username,
            .password_hash = credentials.password_hash,
            .token = credentials.token,
        };
    }

    /// Assumes `storage.mutex` is locked.
    /// Returns the index of created account.
    fn addLocked(
        storage: *Storage,
        io: Io,
        gpa: Allocator,
        username: Username,
        password: []const u8,
    ) !u32 {
        const password_hash = PasswordHash.hash(io, password) catch return error.Unexpected;
        const token: Token = .random(io);
        try storage.map.put(gpa, username, .{
            .password_hash = password_hash,
            .token = token,
        });

        const index: u32 = @intCast(storage.map.count() - 1);
        return index;
    }

    pub const SaveError = error{
        /// Check `diag` for more info.
        FileSystemFailure,
    };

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

    pub fn save(storage: *Storage, io: Io, diag: *SaveDiagnostics) !void {
        var af = storage.dir.createFileAtomic(io, storage.sub_path, .{
            .replace = true,
        }) catch |err| return diag.fail(.file_create, err);
        defer af.deinit(io);

        var file_write_buffer: [4096]u8 = undefined;
        var file_writer = af.file.writer(io, &file_write_buffer);

        var vec: [2][]const u8 = mapToVec(&storage.map);
        file_writer.interface.writeVecAll(&vec) catch |err| switch (err) {
            error.WriteFailed => return diag.fail(.file_write, file_writer.err.?),
        };
        file_writer.interface.flush() catch |err| switch (err) {
            error.WriteFailed => return diag.fail(.file_write, file_writer.err.?),
        };
        af.replace(io) catch |err| return diag.fail(.file_replace, err);
    }

    fn mapToVec(map: *Map) [2][]u8 {
        return .{ @ptrCast(map.keys()), @ptrCast(map.values()) };
    }
};
