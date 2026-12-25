const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log.scoped(.@"roze-sdk");

const roze = @import("roze");
const http = roze.http;
const Account = roze.Account;

const response_body_size_max = 4096;

pub const RunError = error{
    AlreadyReported,
} || Io.Cancelable;

pub const RunOptions = struct {
    address: Io.net.IpAddress,
    storage: *Account.Storage,
};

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

    log.info("waiting for requests at http://{f}", .{options.address});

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
            .storage = options.storage,
        };

        group.concurrent(io, serveStream, .{ io, stream, context }) catch |err| switch (err) {
            error.ConcurrencyUnavailable => stream.close(io),
        };
    }
}

const Context = struct {
    gpa: Allocator,
    storage: *Account.Storage,
};

fn serveStream(io: Io, stream: Io.net.Stream, context: Context) Io.Cancelable!void {
    defer stream.close(io);

    var stream_read_buffer: [16384]u8 = undefined;
    var stream_reader = stream.reader(io, &stream_read_buffer);

    var stream_write_buffer: [16384]u8 = undefined;
    var stream_writer = stream.writer(io, &stream_write_buffer);

    handleRequest(
        io,
        &stream_reader.interface,
        &stream_writer.interface,
        context,
    ) catch |err| switch (err) {
        error.AlreadyReported => {},
        error.OutOfMemory => {},
        error.EndOfStream => {},
        error.Canceled => |e| return e,
        error.ReadFailed => switch (stream_reader.err.?) {
            error.Canceled => |e| return e,
            else => {},
        },
        error.WriteFailed => switch (stream_writer.err.?) {
            error.Canceled => |e| return e,
            else => {},
        },
        error.ResponseOversize => log.debug(
            "response oversize, consider raising response_body_size_max",
            .{},
        ),
    };
}

fn handleRequest(io: Io, reader: *Io.Reader, writer: *Io.Writer, context: Context) !void {
    const gpa = context.gpa;
    var request_target_buffer: [256]u8 = undefined;
    var body_decrypt_buffer: [2048]u8 = undefined;
    var encode_buffer: [response_body_size_max]u8 = undefined;
    var encrypt_buffer: [response_body_size_max + roze.crypto.overhead]u8 = undefined;

    const request = http.Request.receive(.{
        .reader = reader,
        .writer = writer,
        .target_buffer = &request_target_buffer,
    }) catch |err| return switch (err) {
        error.ReadFailed => |e| e,
        error.EndOfStream => |e| e,
        error.StreamTooLong => log.debug("read buffer exceeded by request headers", .{}),
        error.HttpHeadersUnexpected => log.debug("received unexpected http headers", .{}),
        error.HttpRequestTargetOversize => log.debug("path buffer exceeded", .{}),
        error.HttpRequestBodyOversize => log.debug("read buffer exceeded by request body", .{}),
    };

    var io_source: std.Random.IoSource = .{ .io = io };
    const session: Session = try .init(io_source.interface(), &request, .{
        .response_plain = &encode_buffer,
        .response_encrypt = &encrypt_buffer,
    });
    const body_string = session.decryptBody(&body_decrypt_buffer) catch |err| return switch (err) {
        error.AlreadyReported => {},
        error.WriteFailed => |e| e,
        error.BodyDecryptBufferOversize => log.debug("body decrypt buffer exceeded", .{}),
    };

    const Path = enum {
        @"/api/v3/safeLogin",
        @"/api/v3/fetchCurrentToken",
        @"/api/v3/passport/role/query",
        @"/api/v3/passport/identity-token/issue",
        @"/api/compliance/policy/evaluate",
        @"/api/passport-marketing-sub/query",
        @"/apiv3/game/client/queryAllProducts",
    };

    const target = request.head.splitTarget();
    const path = std.meta.stringToEnum(Path, target.path) orelse {
        log.debug("unhandled request: {q}", .{request.head.target});
        return session.fail(.not_found);
    };

    switch (path) {
        .@"/api/v3/safeLogin" => {
            var parse_diag: roze.json_parse.Diagnostics = undefined;
            const body = roze.json_parse.fromSlice(SafeLoginRequest, .{
                .source = body_string,
                .diagnostics = &parse_diag,
            }) catch |err| switch (err) {
                error.JsonParseFailed => return session.failJsonParse(&parse_diag),
            };

            const extra_params = roze.json_parse.fromSlice(SafeLoginRequest.ExtraParams, .{
                .source = body.extraParams,
                .diagnostics = &parse_diag,
            }) catch |err| switch (err) {
                error.JsonParseFailed => return session.failJsonParse(&parse_diag),
            };

            var save_diag: Account.Storage.SaveDiagnostics = undefined;
            const account = context.storage.getOrAdd(io, gpa, .{
                .username = extra_params.account,
                .password = extra_params.password,
                .save_diagnostics = &save_diag,
            }) catch |err| switch (err) {
                error.Canceled => |e| return e,
                error.OutOfMemory => |e| return e,
                error.Unexpected => {
                    log.err("unexpected error occurred", .{});
                    return session.fail(.internal_server_error);
                },
                error.FileSystemFailure => {
                    log.err("failed to save account storage: {f}", .{save_diag});
                    return session.fail(.internal_server_error);
                },
                error.CredentialsInvalid, error.PasswordMismatch => {
                    // TODO: proper response (json with an erroneous retcode and message)
                    return session.fail(.bad_request);
                },
            };

            log.debug("successfully logged into account with uid {d}", .{account.uid});

            var uid_string_buffer: Account.Uid.ToStringBuffer = undefined;
            const uid_string = account.uid.toString(&uid_string_buffer);
            var token_with_uid_buffer: Account.Token.WithUidBuffer = undefined;
            const token_with_uid = account.token.withUid(&token_with_uid_buffer, account.uid);

            return session.respond(Response.SafeLogin, &.{
                .channelToken = token_with_uid,
                .channelUid = uid_string,
                .heiToken = token_with_uid,
                .passportId = @backingInt(account.uid),
                .sdkUid = uid_string,
                .unionid = extra_params.account,
                .subChannelName = "email",
                .privacyAgreementStatus = 1,
                .expireDuration = std.math.maxInt(u32),
            });
        },
        .@"/api/v3/fetchCurrentToken" => {
            var parse_diag: roze.json_parse.Diagnostics = undefined;
            const body = roze.json_parse.fromSlice(FetchCurrentTokenRequest, .{
                .source = body_string,
                .diagnostics = &parse_diag,
            }) catch |err| switch (err) {
                error.JsonParseFailed => return session.failJsonParse(&parse_diag),
            };

            const token_with_uid = Account.Token.WithUid.parse(body.channelToken) orelse
                return session.fail(.bad_request);

            const account = try context.storage.getByUid(io, token_with_uid.uid) orelse
                return session.fail(.bad_request);
            if (!account.token.eql(&token_with_uid.token.chars))
                // TODO: proper response (json with an erroneous retcode and message)
                return session.fail(.bad_request);

            var uid_string_buffer: Account.Uid.ToStringBuffer = undefined;
            const uid_string = account.uid.toString(&uid_string_buffer);

            return session.respond(Response.FetchCurrentToken, &.{
                .channelToken = body.channelToken,
                .channelUid = uid_string,
                .expireDuration = std.math.maxInt(u32),
                .heiToken = body.channelToken,
                .passportId = @backingInt(account.uid),
                .sdkUid = body.channelToken,
                .type = "cache",
            });
        },
        .@"/api/v3/passport/role/query" => {
            return session.respond(Response.PassportRole, &.{
                .list = &.{},
            });
        },
        .@"/api/v3/passport/identity-token/issue" => {
            return session.respond(Response.IdentityToken, &.{
                .identityToken = "mostsecuretokenever",
                .expireDuration = std.math.maxInt(u32),
            });
        },
        .@"/api/compliance/policy/evaluate" => {
            return session.respond(Response.Compliance, &.{});
        },
        .@"/api/passport-marketing-sub/query" => {
            return session.respond(Response.Marketing, &.{
                .subStatus = 0,
                .authorizationSource = 0,
            });
        },
        .@"/apiv3/game/client/queryAllProducts" => {
            return session.respond(Response.AllProducts, &.{
                .version = "1.0",
                .countryCode = "SG",
                .products = &.{},
            });
        },
    }
}

const SafeLoginRequest = struct {
    platform: []const u8,
    channelName: []const u8,
    subChannelName: []const u8,
    appId: []const u8,
    udid: []const u8,
    serverNode: []const u8,
    extraParams: [:0]u8,
    channelUid: []const u8,
    channelToken: []const u8,
    deviceModel: []const u8,
    deviceBrand: []const u8,

    const ExtraParams = struct {
        account: []const u8,
        password: []const u8,
    };
};

const FetchCurrentTokenRequest = struct {
    platform: []const u8,
    channelName: []const u8,
    subChannelName: []const u8,
    appId: []const u8,
    udid: []const u8,
    serverNode: []const u8,
    heiToken: []const u8,
    channelToken: []const u8,
    avatarPermission: []const u8,
};

const Response = struct {
    code: i32,
    message: []const u8,
    data: ?[]const u8,

    const Encrypted = struct {
        code: i32,
        message: []const u8,
        data: Data,

        const Data = struct {
            ciphertext: []const u8,

            pub fn jsonStringify(data: Data, jws: anytype) !void {
                try jws.print("\"{b64}\"", .{data.ciphertext});
            }
        };
    };

    const SafeLogin = struct {
        channelToken: []const u8,
        channelUid: []const u8,
        expireDuration: u64,
        heiToken: []const u8,
        passportId: u64,
        privacyAgreementStatus: u8,
        sdkUid: []const u8,
        subChannelName: []const u8,
        unionid: []const u8,
    };

    const FetchCurrentToken = struct {
        channelToken: []const u8,
        channelUid: []const u8,
        expireDuration: u64,
        heiToken: []const u8,
        passportId: u64,
        sdkUid: []const u8,
        type: []const u8,
    };

    const PassportRole = struct {
        list: []const Entry,

        const Entry = struct {};
    };

    const IdentityToken = struct {
        identityToken: []const u8,
        expireDuration: u64,
    };

    const Compliance = struct {};

    const Marketing = struct {
        subStatus: u32,
        authorizationSource: u32,
    };

    const AllProducts = struct {
        version: []const u8,
        countryCode: []const u8,
        products: []const Entry,

        const Entry = struct {};
    };
};

const Session = struct {
    csprng: std.Random,
    key: ?roze.crypto.DerivedKey,
    request: *const http.Request,
    buffers: Buffers,

    const Buffers = struct {
        /// Buffer for response plaintext encoding.
        response_plain: []u8,
        /// Buffer for response encryption.
        /// Length must be `response_plain.len` + `roze.crypto.overhead`.
        response_encrypt: []u8,
    };

    fn init(csprng: std.Random, http_request: *const http.Request, buffers: Buffers) !Session {
        assert(buffers.response_encrypt.len == buffers.response_plain.len + roze.crypto.overhead);
        var session: Session = .{
            .csprng = csprng,
            .key = null,
            .request = http_request,
            .buffers = buffers,
        };

        if (http_request.meta.client_public_key) |client_public_key| {
            session.key = roze.crypto.DerivedKey.derive(&client_public_key.der) catch
                return session.fail(.bad_request);
        }

        return session;
    }

    fn decryptBody(session: *const Session, buffer: []u8) ![:0]u8 {
        const key = session.key orelse return session.request.body;

        const body_encoded = session.request.body;
        const size = std.base64.standard.Decoder.calcSizeForSlice(body_encoded) catch
            return session.fail(.bad_request);

        const body_decoded = body_encoded[0..size];
        std.base64.standard.Decoder.decode(body_decoded, body_encoded) catch
            return session.fail(.bad_request);

        return roze.crypto.decryptSentinel(0, .{
            .key = key,
            .output_buffer = buffer,
            .input = body_decoded,
            .associated = &.{},
        }) catch |err| return switch (err) {
            error.NoSpaceLeft => error.BodyDecryptBufferOversize,
            error.BadPayload => session.fail(.bad_request),
        };
    }

    fn fail(
        session: *const Session,
        status: http.Status,
    ) (Io.Writer.Error || error{AlreadyReported}) {
        try session.request.respondPlainStatus(status);
        return error.AlreadyReported;
    }

    fn failJsonParse(
        session: *const Session,
        diag: *const roze.json_parse.Diagnostics,
    ) (Io.Writer.Error || error{AlreadyReported}) {
        log.debug("failed to parse request: {f}", .{diag});
        return session.fail(.bad_request);
    }

    fn respond(
        session: *const Session,
        comptime Data: type,
        data: *const Data,
    ) !void {
        const plain = mem.print(session.buffers.response_plain, "{f}", .{
            std.json.fmt(data, .{}),
        }) catch |err| switch (err) {
            error.NoSpaceLeft => return error.ResponseOversize,
        };
        const key = session.key orelse {
            const body: Response = .{
                .code = 0,
                .message = "",
                .data = plain,
            };
            return session.request.respondJson(body);
        };

        // response_encrypt.len is asserted in `init`.
        const encrypted = session.buffers.response_encrypt[0 .. plain.len + roze.crypto.overhead];

        var iv: [12]u8 = undefined;
        session.csprng.bytes(&iv);
        roze.crypto.encrypt(.{
            .iv = iv,
            .key = key,
            .plaintext = plain,
            .ciphertext = encrypted,
            .associated = &.{},
        });

        const body: Response.Encrypted = .{
            .code = 0,
            .message = "",
            .data = .{ .ciphertext = encrypted },
        };
        return session.request.respondJson(body);
    }
};
