const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Allocator = std.mem.Allocator;
const log = std.log.scoped(.@"roze-dir");

const roze = @import("roze");
const http = roze.http;

const queryversionres_json = @embedFile("queryversionres.json");

pub const RunError = error{
    AlreadyReported,
} || Io.Cancelable;

pub const RunOptions = struct {
    address: Io.net.IpAddress,
    scene_address: Io.net.Ip4Address,
    world_id: u32,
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

    var static_response_arena: std.heap.ArenaAllocator = .init(gpa);
    defer static_response_arena.deinit();
    const arena = static_response_arena.allocator();

    var client_url_worlds_buffer: [1]ClientUrl.World = undefined;
    const client_url_manifest_rsp = buildClientUrlResponse(
        arena,
        options.world_id,
        server.socket.address,
        &client_url_worlds_buffer,
    ) catch |err| return fatal(
        "failed to build client url response: {t}",
        .{err},
    );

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
            .world_id = options.world_id,
            .scene_address = options.scene_address,
            .client_url_manifest_response = client_url_manifest_rsp,
        };

        group.concurrent(io, serveStream, .{ io, stream, context }) catch |err| switch (err) {
            error.ConcurrencyUnavailable => stream.close(io),
        };
    }
}

fn buildClientUrlResponse(
    arena: Allocator,
    world_id: u32,
    dir_address: Io.net.IpAddress,
    worlds_buffer: *[1]ClientUrl.World,
) !ClientUrl.Response {
    var worlds: std.ArrayList(ClientUrl.World) = .initBuffer(worlds_buffer);
    worlds.appendAssumeCapacity(.{
        .world = world_id,
        .name = "Roze",
    });

    return .{
        .ReqResult = "OK",
        .ErrorCode = "",
        .Ext = "",
        .Data = .{
            .configured = true,
            .audit = false,
            .ea = false,
            .area = "EU",
            .region = "glb_release",
            .urls = .{
                .EU = .{
                    .urls = .{
                        .AnnouncementUrl = try arena.print("http://{f}", .{dir_address}),
                        .GachaRecordUrl = try arena.print("http://{f}/gacha/redirect", .{dir_address}),
                        .HotUpdateUrl = try arena.print("http://{f}", .{dir_address}),
                        .ServerUrl = try arena.print("http://{f}/server_info", .{dir_address}),
                    },
                    .worlds = worlds.items,
                },
            },
        },
    };
}

const Context = struct {
    world_id: u32,
    scene_address: Io.net.Ip4Address,
    client_url_manifest_response: ClientUrl.Response,
};

fn serveStream(io: Io, stream: Io.net.Stream, context: Context) Io.Cancelable!void {
    defer stream.close(io);

    var stream_read_buffer: [16384]u8 = undefined;
    var stream_reader = stream.reader(io, &stream_read_buffer);

    var stream_write_buffer: [16384]u8 = undefined;
    var stream_writer = stream.writer(io, &stream_write_buffer);

    handleRequest(
        &stream_reader.interface,
        &stream_writer.interface,
        context,
    ) catch |err| switch (err) {
        error.EndOfStream => {},
        error.ReadFailed => switch (stream_reader.err.?) {
            error.Canceled => |e| return e,
            else => {},
        },
        error.WriteFailed => switch (stream_writer.err.?) {
            error.Canceled => |e| return e,
            else => {},
        },
    };
}

fn handleRequest(reader: *Io.Reader, writer: *Io.Writer, context: Context) !void {
    var request_target_buffer: [1024]u8 = undefined;

    const http_request = http.Request.receive(.{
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

    const target = http_request.head.splitTarget();

    if (mem.eql(u8, target.path, "/query_client_url")) {
        return http_request.respondJson(context.client_url_manifest_response);
    } else if (mem.endsWith(u8, target.path, "/queryversionres")) {
        return http_request.respondString(.{
            .status = .ok,
            .content_type = "application/json",
        }, queryversionres_json);
    } else if (mem.endsWith(u8, target.path, "/server_info")) {
        const response: ServerInfo.Response = .{
            .Code = 200,
            .ErrorMsg = "",
            .server_info = &.{.{
                .id = 1337,
                .world_id = context.world_id,
                .name = "Roze",
                .addr = .{ .ipv4 = context.scene_address },
                .addrs = &.{.{ .ipv4 = context.scene_address }},
                .branch = "1.0",
                .private = 0,
                .tag = "Release",
                .status = 1,
            }},
            .auth_info = .{ .phone = "", .mail = "" },
        };

        try http_request.respondJson(response);
    } else {
        log.debug("unhandled request: {q}", .{http_request.head.target});
        return http_request.respondPlainStatus(.not_found);
    }
}

const ServerAddress = struct {
    ipv4: Io.net.Ip4Address,

    pub fn jsonStringify(sa: *const ServerAddress, jws: anytype) !void {
        try jws.beginObject();
        try jws.objectField("ip");
        const octets = sa.ipv4.bytes;
        try jws.print("\"{d}.{d}.{d}.{d}\"", .{ octets[0], octets[1], octets[2], octets[3] });
        try jws.objectField("port");
        try jws.write(sa.ipv4.port);
        try jws.endObject();
    }
};

const ServerInfo = struct {
    id: u32,
    world_id: u32,
    name: []const u8,
    addr: ServerAddress,
    addrs: []const ServerAddress,
    branch: []const u8,
    private: u1,
    tag: []const u8,
    status: u8,

    const AuthInfo = struct {
        phone: []const u8,
        mail: []const u8,
    };

    const Response = struct {
        Code: u16,
        ErrorMsg: []const u8,
        server_info: []const ServerInfo,
        auth_info: AuthInfo,
    };
};

const ClientUrl = struct {
    configured: bool,
    audit: bool,
    ea: bool,
    area: []const u8,
    region: []const u8,
    urls: struct {
        EU: struct {
            urls: UrlList,
            worlds: []const World,
        },
    },

    const UrlList = struct {
        AnnouncementUrl: []const u8,
        GachaRecordUrl: []const u8,
        HotUpdateUrl: []const u8,
        ServerUrl: []const u8,
    };

    const World = struct {
        world: u32,
        name: []const u8,
    };

    const Response = struct {
        ReqResult: []const u8,
        ErrorCode: []const u8,
        Ext: []const u8,
        Data: ClientUrl,
    };
};
