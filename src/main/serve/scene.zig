const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Allocator = std.mem.Allocator;
const log = std.log.scoped(.@"roze-scene");

const roze = @import("roze");
const protobuf = roze.protobuf;
const telemetry = roze.diag;

pub const RunOptions = struct {
    address: Io.net.IpAddress,
    sdk_account_storage: *roze.Account.Storage,
    world_id: u32,
    player_storage_dir: Io.Dir,
};

pub const RunError = error{
    AlreadyReported,
} || Io.Cancelable;

fn fatal(comptime fmt: []const u8, args: anytype) error{AlreadyReported} {
    log.err(fmt, args);
    return error.AlreadyReported;
}

pub fn run(io: Io, gpa: Allocator, options: RunOptions) RunError!noreturn {
    var server = options.address.listen(io, .{
        .reuse_address = true,
        .kernel_backlog = 64,
    }) catch |err| return switch (err) {
        error.Canceled => |e| e,
        error.AddressInUse => fatal("address {qf} is already in use", .{options.address}),
        else => |e| fatal("failed to listen at {qf}: {t}", .{ options.address, e }),
    };
    defer server.deinit(io);

    var group: Io.Group = .init;
    defer group.cancel(io);

    log.info("listening at tcp://{f}", .{options.address});

    accept: while (true) {
        const stream = server.accept(io) catch |err| switch (err) {
            error.Canceled => |e| return e,
            error.BlockedByFirewall, error.ConnectionAborted => continue :accept,
            else => |e| {
                log.warn("tcp accept failed: {t}", .{e});
                continue :accept;
            },
        };

        const context: Context = .{
            .gpa = gpa,
            .sdk_account_storage = options.sdk_account_storage,
            .world_id = options.world_id,
            .player_storage_dir = options.player_storage_dir,
        };

        group.concurrent(io, serveStream, .{ io, context, stream }) catch |err| switch (err) {
            error.ConcurrencyUnavailable => stream.close(io),
        };
    }
}

const Context = struct {
    gpa: Allocator,
    sdk_account_storage: *roze.Account.Storage,
    world_id: u32,
    player_storage_dir: Io.Dir,
};

fn serveStream(io: Io, context: Context, stream: Io.net.Stream) Io.Cancelable!void {
    defer stream.close(io);
    telemetry.connOpen();
    defer telemetry.connClose();

    var buffers = roze.SilverConnectionTcp.Buffers.alloc(context.gpa) catch |err| switch (err) {
        error.OutOfMemory => return log.debug(
            "failed to allocate resources for connection from {f}",
            .{stream.socket.address},
        ),
    };
    defer buffers.deinit(context.gpa);

    log.debug("new client from {f}", .{stream.socket.address});
    defer log.debug("client from {f} disconnected", .{stream.socket.address});

    var stream_reader = stream.reader(io, buffers.reader);
    var stream_writer = stream.writer(io, buffers.writer);

    var connection: roze.SilverConnectionTcp = .init(
        &stream_reader.interface,
        &stream_writer.interface,
        buffers.internal,
    );
    serveConnection(io, context, &connection) catch |err| return switch (err) {
        error.Canceled => |e| e,
        error.SilverConnectionClosing => log.debug("connection closing (eof) for client from {f}", .{stream.socket.address}),
        error.SilverConnectionWriteFailed => switch (stream_writer.err.?) {
            error.Canceled => |e| e,
            else => log.warn("write failed for client from {f}: {t}", .{ stream.socket.address, stream_writer.err.? }),
        },
        error.SilverConnectionReadFailed => switch (stream_reader.err.?) {
            error.Canceled => |e| e,
            else => log.warn("read failed for client from {f}: {t}", .{ stream.socket.address, stream_reader.err.? }),
        },
        error.SilverProtocolFailure => log.debug(
            "protocol failure for client from {f}",
            .{stream.socket.address},
        ),
        error.UnexpectedMessage => log.debug(
            "received unexpected message from {f}",
            .{stream.socket.address},
        ),
        error.OutgoingPacketOversize => log.warn("outgoing packet oversize for client from {f}", .{stream.socket.address}),
        error.IncomingPacketOversize => log.warn("incoming packet oversize for client from {f}", .{stream.socket.address}),
        error.OutOfMemory => log.warn("out of memory serving client from {f}", .{stream.socket.address}),
        error.ProtobufDecodeFailed => log.warn("protobuf decode failed for client from {f}", .{stream.socket.address}),
        error.AlreadyReported => log.warn("session already reported error for client from {f}", .{stream.socket.address}),
    };
}

fn serveConnection(io: Io, context: Context, connection: *roze.SilverConnectionTcp) !void {
    log.info("connection established, starting handshake", .{});
    try connection.establish(io);
    log.info("handshake done, waiting for login packet", .{});

    const login_result = handleSessionLogin(
        io,
        connection,
        &context,
    ) catch |err| switch (err) {
        error.Canceled => |e| return e,
        error.LoginFailed => {
            log.warn("session login failed: LoginFailed", .{});
            return;
        },

        else => |e| {
            log.warn("session login failed: {t}", .{e});
            return e;
        },
    };
    const role_id = login_result.account_uid;
    log.info("login accepted role_id={d}, entering packet loop", .{role_id});

    var player_storage_path_buffer: ["4294967295.bin".len]u8 = undefined;
    const player_storage_path = mem.print(
        &player_storage_path_buffer,
        "{d}.bin",
        .{role_id},
    ) catch |err| switch (err) {
        error.NoSpaceLeft => unreachable,
    };

    var player_storage: roze.Player.Storage = undefined;
    if (context.player_storage_dir.openFile(io, player_storage_path, .{})) |file| {
        defer file.close(io);
        var file_read_buffer: [2048]u8 = undefined;
        var file_reader = file.reader(io, &file_read_buffer);
        var diag: roze.Player.Storage.LoadDiagnostics = undefined;
        player_storage.load(&diag, &file_reader) catch |err| switch (err) {
            error.Canceled => |e| return e,
            error.BadSaveFile => {
                log.warn(
                    "failed to load storage file for player with id {d}: {f}",
                    .{ role_id, diag },
                );
                return error.AlreadyReported;
            },
        };
    } else |err| switch (err) {
        error.FileNotFound => roze.Player.fillStorageWithDefaults(&player_storage),
        error.Canceled => |e| return e,
        else => |e| {
            log.warn("failed to open storage file for player with id {d}: {t}", .{ role_id, e });
            return error.AlreadyReported;
        },
    }

    while (true) {
        const message = try connection.receiveProto(io);
        const message_head = message.head orelse
            return log.debug("received message has no header", .{});
        log.debug("recv proto head cmd={d} version={d} body_len={d} role_id={d}", .{
            message_head.cmd,
            message_head.version,
            message.body.len,
            role_id,
        });

        var session: roze.Session = .{
            .time = .now(io, .real),
            .connection = connection,
            .message_head = message_head,
            .message_body = message.body,
            .role_id = @backingInt(login_result.account_uid),
            .world_id = context.world_id,
            .player = .init(.{ .storage = &player_storage }),
        };

        const handler_found = try roze.commands.execute(&session);
        if (!handler_found) {
            if (std.enums.fromInt(roze.protobuf.gen.EClientServerCmds, message_head.cmd)) |id| {
                log.warn("unhandled cmd: {t}", .{id});
            } else {
                log.warn("illegal cmd: {d}", .{message_head.cmd});
            }
        }

        if (session.player.storage_needs_save) {
            var diag: roze.Player.Storage.SaveDiagnostics = undefined;
            session.player.storage.saveToFile(
                io,
                &diag,
                context.player_storage_dir,
                player_storage_path,
            ) catch |err| switch (err) {
                error.Canceled => |e| return e,
                error.FileSystemFailure => {
                    log.warn(
                        "failed to save storage for player with id {d}: {f}",
                        .{ role_id, diag },
                    );
                    return error.AlreadyReported;
                },
            };
        }
    }
}

const LoginResult = struct {
    account_uid: roze.Account.Uid,
};

fn handleSessionLogin(
    io: Io,
    connection: *roze.SilverConnectionTcp,
    context: *const Context,
) !LoginResult {
    // The client opens the scene connection on login (CS_ACCOUNT_LOGIN) and again on
    // reconnect (CS_ACCOUNT_INFO_QUERY_REQ with an empty body). The original roze
    // only handled the former and dropped the latter, leaving the client in a
    // reconnect loop. For the reconnect path we reply with account info and keep the
    // connection as role 1 without requiring a fresh token.
    const message = try connection.receiveProto(io);
    const message_head = message.head orelse return error.UnexpectedMessage;
    log.info("first scene packet cmd={d} version={d} body_len={d}", .{
        message_head.cmd,
        message_head.version,
        message.body.len,
    });
    if (message_head.cmd == @backingInt(protobuf.gen.EClientServerCmds.CS_ACCOUNT_INFO_QUERY_REQ)) {
        log.info("reconnect session (CS_ACCOUNT_INFO_QUERY_REQ), using role 1", .{});
        const role_id: u64 = 1;
        try connection.sendProto(.SC_ACCOUNT_INFO_QUERY_RSP, protobuf.gen.SC_Account_Info_Query_Rsp{
            .result = 0,
            .base_info = .{
                .role_id = role_id,
                .role_name = "xeondev",
                .gender = .ENM_GENDER_FEMALE,
                .role_name_inited = true,
                .level_data = .{
                    .world_level_max = roze.Player.default_world_level,
                    .world_level_cur = roze.Player.default_world_level,
                    .team_level = roze.Player.default_team_level,
                    .team_exp = 0,
                },
                .player_attr = &.{
                    .{
                        .attr_type = @backingInt(protobuf.gen.PlayerAttrType.ENM_PLAYER_ATTR_COIN),
                        .value = .{ .value_uint32 = 1337 },
                    },
                    .{
                        .attr_type = @backingInt(protobuf.gen.PlayerAttrType.ENM_PLAYER_ATTR_SATIETY),
                        .value = .{ .value_uint32 = 100 },
                    },
                    .{
                        .attr_type = @backingInt(protobuf.gen.PlayerAttrType.ENM_PLAYER_ATTR_STAMINA_CUR),
                        .value = .{ .value_uint32 = 100 },
                    },
                    .{
                        .attr_type = @backingInt(protobuf.gen.PlayerAttrType.ENM_PLAYER_ATTR_STAMINA_FULLTIME),
                        .value = .{ .value_uint32 = 100 },
                    },
                },
            },
        });
        return .{ .account_uid = @enumFromInt(@as(u32, @intCast(role_id))) };
    }
    if (message_head.cmd != @backingInt(protobuf.gen.EClientServerCmds.CS_ACCOUNT_LOGIN)) {
        log.warn("received unexpected first cmd {d} len={d}", .{ message_head.cmd, message.body.len });
        return error.UnexpectedMessage;
    }

    const request = try protobuf.decode(protobuf.gen.CS_Account_Login.Decoded, message.body);

    const token_with_uid = roze.Account.Token.WithUid.parse(request.channel_token) orelse
        return error.LoginFailed;
    const account = try context.sdk_account_storage.getByUid(io, token_with_uid.uid) orelse
        return error.LoginFailed;
    if (!account.token.eql(&token_with_uid.token.chars)) return error.LoginFailed;

    const response: protobuf.gen.SC_Account_Login = .{
        .world_id = context.world_id,
        .timestamp = Io.Timestamp.now(io, .real).toMilliseconds(),
        .brief_role = .{ .role_id = @backingInt(account.uid) },
    };

    try connection.sendProto(.SC_ACCOUNT_LOGIN, response);
    return .{ .account_uid = account.uid };
}
