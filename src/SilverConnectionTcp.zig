writer: *Io.Writer,
reader: *Io.Reader,
keys: ?Keys,
buffers: Buffers.Internal,

const SilverConnectionTcp = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const X25519 = std.crypto.dh.X25519;
const Blake2b512 = std.crypto.hash.blake2.Blake2b512;
const Blake2b256 = std.crypto.hash.blake2.Blake2b256;

const roze = @import("roze.zig");
const protobuf = roze.protobuf;
const diag = @import("diag.zig");

pub const SendError = error{
    SilverConnectionWriteFailed,
    OutgoingPacketOversize,
};

pub const ReceiveError = error{
    SilverConnectionClosing,
    SilverConnectionReadFailed,
    SilverProtocolFailure,
    IncomingPacketOversize,
};

pub const max_msg_pkg_size: usize = 1024000;
pub const max_send_buff_len: usize = 1024000;
pub const max_recv_buff_len: usize = 1024000;

pub const Buffers = struct {
    reader: []u8,
    writer: []u8,
    internal: Internal,

    const allocation_size = max_msg_pkg_size * 5;

    pub const Internal = struct {
        decrypt: []u8,
        message_encoding: []u8,
        package_encoding: []u8,
    };

    /// Performs a single allocation for all buffers.
    pub fn alloc(gpa: Allocator) Allocator.Error!Buffers {
        var allocation: std.ArrayList(u8) = try .initCapacity(gpa, allocation_size);
        defer assert(allocation.unusedCapacitySlice().len == 0);

        return .{
            .reader = allocation.addManyAsSliceAssumeCapacity(max_msg_pkg_size),
            .writer = allocation.addManyAsSliceAssumeCapacity(max_msg_pkg_size),
            .internal = .{
                .decrypt = allocation.addManyAsSliceAssumeCapacity(max_msg_pkg_size),
                .message_encoding = allocation.addManyAsSliceAssumeCapacity(max_msg_pkg_size),
                .package_encoding = allocation.addManyAsSliceAssumeCapacity(max_msg_pkg_size),
            },
        };
    }

    pub fn deinit(buffers: *Buffers, gpa: Allocator) void {
        const allocation_base = buffers.reader.ptr;
        gpa.free(allocation_base[0..allocation_size]);
    }
};

pub fn init(
    reader: *Io.Reader,
    writer: *Io.Writer,
    buffers: Buffers.Internal,
) SilverConnectionTcp {
    return .{
        .reader = reader,
        .writer = writer,
        .keys = null,
        .buffers = buffers,
    };
}

fn receive(sct: *SilverConnectionTcp) ReceiveError!Packet {
    diag.bumpRxPacket();
    const packet_raw = receivePlain(sct.reader) catch |err| return switch (err) {
        error.EndOfStream => error.SilverConnectionClosing,
        error.ReadFailed => error.SilverConnectionReadFailed,
        error.IncomingPacketOversize => |e| e,
    };

    const keys = sct.keys orelse return packet_raw;
    const data = roze.crypto.decrypt(.{
        .associated = &packet_raw.header,
        .output_buffer = sct.buffers.decrypt,
        .input = packet_raw.data,
        .key = .{ .bytes = keys.decrypt },
    }) catch |err| return switch (err) {
        error.NoSpaceLeft => error.IncomingPacketOversize,
        error.BadPayload => error.SilverProtocolFailure,
    };

    return .{ .header = packet_raw.header, .data = data };
}

fn receivePlain(reader: *Io.Reader) !Packet {
    const header = (try reader.takeArray(5)).*;
    const size = mem.readInt(u32, header[1..5], .big);

    if (reader.buffer.len < size) return error.IncomingPacketOversize;
    const data = try reader.take(size);
    return .{ .header = header, .data = data };
}

fn send(sct: *SilverConnectionTcp, kind: Packet.Kind, data: []const u8) SendError!void {
    diag.bumpTxPacket();
    if (sct.keys) |*keys| {
        const iv: [12]u8 = @bitCast(keys.iv_counter);
        sendEncrypted(sct.writer, kind, data, keys.encrypt, iv) catch |err| return switch (err) {
            error.WriteFailed => error.SilverConnectionWriteFailed,
            error.OutgoingPacketOversize => |e| e,
        };

        keys.iv_counter +%= 1;
    } else {
        sendUnencrypted(sct.writer, kind, data) catch |err| return switch (err) {
            error.WriteFailed => error.SilverConnectionWriteFailed,
        };
    }
}

fn sendUnencrypted(w: *Io.Writer, kind: Packet.Kind, data: []const u8) !void {
    try w.writeByte(@backingInt(kind));
    try w.writeInt(u32, @intCast(data.len), .big);
    try w.writeAll(data);
    try w.flush();
}

fn sendEncrypted(
    w: *Io.Writer,
    kind: Packet.Kind,
    data: []const u8,
    key: [32]u8,
    iv: [12]u8,
) !void {
    const encrypted_data_len = data.len + roze.crypto.overhead;
    if (w.buffer.len < encrypted_data_len) return error.OutgoingPacketOversize;

    var header: [5]u8 = undefined;
    header[0] = @backingInt(kind);
    mem.writeInt(u32, header[1..5], @intCast(encrypted_data_len), .big);
    try w.writeAll(&header);

    const ciphertext = try w.writableSlice(encrypted_data_len);
    roze.crypto.encrypt(.{
        .key = .{ .bytes = key },
        .iv = iv,
        .associated = &header,
        .plaintext = data,
        .ciphertext = ciphertext,
    });

    try w.flush();
}

fn expect(sct: *SilverConnectionTcp, kind: Packet.Kind) !Packet {
    const packet = try sct.receive();
    if (packet.kind() != kind) return error.SilverProtocolFailure;
    return packet;
}

pub const EstablishError = SendError || ReceiveError;

pub fn establish(sct: *SilverConnectionTcp, io: Io) EstablishError!void {
    const client_hello_packet = try sct.expect(.client_hello);
    const client_hello = Packet.ClientHello.fromSlice(client_hello_packet.data) orelse
        return error.SilverProtocolFailure;

    const client_public_key = client_hello.clientPublicKey();
    const server_key: X25519.KeyPair = .generate(io);
    const shared_key = X25519.scalarmult(server_key.secret_key, client_public_key) catch |err|
        return switch (err) {
            error.IdentityElement => error.SilverProtocolFailure,
        };

    const server_hello: Packet.ServerHello = .pack(.{
        .connection_id = 1,
        .udp_port = 0, // TODO
        .server_public_key = &server_key.public_key,
    });

    try sct.send(.server_hello, &server_hello.bytes);
    sct.keys = .init(.{
        .client_hello = &client_hello,
        .server_hello = &server_hello,
        .shared_key = &shared_key,
    });

    _ = try sct.expect(.client_token);
    const finish: Packet.ServerFinish = .pack(.{
        .retcode = 0,
        .token = &@splat(0), // TODO
    });
    try sct.send(.server_finish, &finish.bytes);
}

pub const Error = ReceiveError || SendError;

pub fn receiveProto(sct: *SilverConnectionTcp, io: Io) Error!protobuf.gen.CSMsgPkg.Decoded {
    while (true) {
        const packet = try sct.receive();
        return switch (packet.kind()) {
            .proto => {
                diag.bumpRxProto();
                return protobuf.decode(protobuf.gen.CSMsgPkg.Decoded, packet.data) catch
                    error.SilverProtocolFailure;
            },
            .heartbeat => {
                diag.bumpHbRx();
                const timestamp: Io.Timestamp = .now(io, .real);
                const heartbeat: Packet.Heartbeat = .pack(.{
                    .timestamp_ms = @bitCast(timestamp.toMilliseconds()),
                    .rtt_ms = 0,
                });

                try sct.send(.heartbeat, &heartbeat.bytes);
                diag.bumpHbTx();
                std.log.scoped(.@"roze-net").info("heartbeat rx -> tx timestamp_ms={d}", .{@as(u64, @bitCast(timestamp.toMilliseconds()))});
                continue;
            },
            else => error.SilverProtocolFailure,
        };
    }
}

pub fn sendProto(
    sct: *SilverConnectionTcp,
    cmd_id: protobuf.gen.EClientServerCmds,
    message_pb: anytype,
) SendError!void {
    var message_writer: Io.Writer = .fixed(sct.buffers.message_encoding);
    protobuf.encode(@TypeOf(message_pb), &message_pb, &message_writer) catch |err| switch (err) {
        error.WriteFailed => return error.OutgoingPacketOversize,
    };

    var package_writer: Io.Writer = .fixed(sct.buffers.package_encoding);
    protobuf.encode(protobuf.gen.CSMsgPkg, &.{
        .head = .{
            .version = 0,
            .cmd = @intCast(@backingInt(cmd_id)),
        },
        .body = message_writer.buffered(),
    }, &package_writer) catch |err| switch (err) {
        error.WriteFailed => return error.OutgoingPacketOversize,
    };
    diag.bumpTxProto();
    std.log.scoped(.@"roze-net").debug("-> {t} ({d}) body_len={d} frame_len={d}", .{
        cmd_id,
        @as(i32, @intCast(@backingInt(cmd_id))),
        message_writer.buffered().len,
        package_writer.buffered().len,
    });
    try sct.send(.proto, package_writer.buffered());
}

const Packet = struct {
    header: [5]u8,
    data: []u8,

    const Kind = enum(u8) {
        client_hello = 1,
        server_hello = 2,
        client_token = 3,
        server_finish = 4,
        proto = 5,
        heartbeat = 6,
        _,
    };

    const DecodeError = Io.Reader.Error || error{PacketOversize};

    fn kind(packet: *const Packet) Kind {
        return @fromBackingInt(packet.header[0]);
    }

    const ClientHello = struct {
        bytes: [size]u8,

        const size = 34;
        const expected_prefix: []const u8 = &.{ 0x00, 0x01 };

        fn fromSlice(data: []const u8) ?ClientHello {
            if (data.len != size) return null;
            if (!mem.startsWith(u8, data, expected_prefix)) return null;

            return .{ .bytes = data[0..size].* };
        }

        fn clientPublicKey(client_hello: *const ClientHello) [32]u8 {
            return client_hello.bytes[2..][0..32].*;
        }
    };

    const ServerHello = struct {
        bytes: [size]u8,

        const size = 48;

        const Options = struct {
            connection_id: u64,
            udp_port: u16,
            server_public_key: *const [32]u8,
        };

        fn pack(options: Options) ServerHello {
            var bytes: [size]u8 = undefined;
            mem.writeInt(u16, bytes[0..2], 1, .big);
            mem.writeInt(u32, bytes[2..6], 0, .big);
            mem.writeInt(u64, bytes[6..14], options.connection_id, .big);
            mem.writeInt(u16, bytes[14..16], options.udp_port, .big);
            @memcpy(bytes[16..48], options.server_public_key);
            return .{ .bytes = bytes };
        }

        fn serverPublicKey(server_hello: *const ServerHello) [32]u8 {
            return server_hello.bytes[16..48].*;
        }
    };

    const ServerFinish = struct {
        bytes: [size]u8,

        const size = 20;

        const Options = struct {
            retcode: u32,
            token: *const [16]u8,
        };

        fn pack(options: Options) ServerFinish {
            var bytes: [size]u8 = undefined;
            mem.writeInt(u32, bytes[0..4], options.retcode, .big);
            @memcpy(bytes[4..20], options.token);
            return .{ .bytes = bytes };
        }
    };

    const Proto = struct {
        bytes: []const u8,
    };

    const Heartbeat = struct {
        bytes: [size]u8,

        const size = 12;

        const Options = struct {
            timestamp_ms: u64,
            rtt_ms: u32,
        };

        fn pack(options: Options) Heartbeat {
            var bytes: [size]u8 = undefined;
            mem.writeInt(u64, bytes[0..8], options.timestamp_ms, .little);
            mem.writeInt(u32, bytes[8..12], options.rtt_ms, .little);
            return .{ .bytes = bytes };
        }
    };
};

const Keys = struct {
    decrypt: [32]u8,
    encrypt: [32]u8,
    iv_counter: u96,

    const tcp_key_name = "silver-gate-v1/tcp";

    const Options = struct {
        client_hello: *const Packet.ClientHello,
        server_hello: *const Packet.ServerHello,
        shared_key: []const u8,
    };

    fn init(options: Options) Keys {
        var seeds: [64]u8 = undefined;
        hashKeySeeds(
            &seeds,
            options.shared_key,
            &options.client_hello.clientPublicKey(),
            &options.server_hello.serverPublicKey(),
        );

        var packets_hash: [32]u8 = undefined;
        hashPackets(&packets_hash, &options.client_hello.bytes, &options.server_hello.bytes);

        const encrypt_seed = seeds[0..32];
        const decrypt_seed = seeds[32..64];

        var keys: Keys = undefined;
        keys.iv_counter = 0;
        derive(&keys.decrypt, decrypt_seed, &packets_hash, tcp_key_name);
        derive(&keys.encrypt, encrypt_seed, &packets_hash, tcp_key_name);
        return keys;
    }

    fn hashKeySeeds(
        seeds: *[64]u8,
        shared_key: []const u8,
        client_public_key: []const u8,
        server_public_key: []const u8,
    ) void {
        var hasher: Blake2b512 = .init(.{});
        hasher.update(shared_key);
        hasher.update(client_public_key);
        hasher.update(server_public_key);
        hasher.final(seeds);
    }

    fn hashPackets(hash: *[32]u8, client_hello: []const u8, server_hello: []const u8) void {
        var hasher: Blake2b256 = .init(.{});
        hasher.update(client_hello);
        hasher.update(server_hello);
        hasher.final(hash);
    }

    fn derive(
        key: *[32]u8,
        key_seed: *const [32]u8,
        packets_hash: *const [32]u8,
        key_name: []const u8,
    ) void {
        var hasher: Blake2b256 = .init(.{ .key = key_seed });
        hasher.update(key_name);
        hasher.update(packets_hash);
        hasher.final(key);
    }
};
