const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const assert = std.debug.assert;
const stringToEnum = std.meta.stringToEnum;
const eqlIgnoreCase = std.ascii.eqlIgnoreCase;

pub const Request = struct {
    head: Head,
    meta: Meta,
    body: [:0]u8,
    writer: *Io.Writer,

    pub const ReceiveOptions = struct {
        reader: *Io.Reader,
        writer: *Io.Writer,
        target_buffer: []u8,
    };

    pub const ReceiveError = Io.Reader.DelimiterError || error{
        /// Received unexpected (likely malformed) data
        HttpHeadersUnexpected,
        /// Target didn't fit into `target_buffer`
        HttpRequestTargetOversize,
        /// Request body exceeds `reader.buffer`
        HttpRequestBodyOversize,
    };

    /// Assumes "Connection: close" and therefore must be called only once per `reader`.
    pub fn receive(options: ReceiveOptions) ReceiveError!Request {
        const head: Head = try .receive(options.reader, options.target_buffer);
        const meta: Meta = try .readHeaders(options.reader);

        const len_with_sentinel = meta.content_length + 1;
        const r = options.reader;
        if (r.buffer.len < len_with_sentinel) return error.HttpRequestBodyOversize;

        try r.rebase(len_with_sentinel + 1);
        const body_unsentineled = try r.take(meta.content_length);
        assert(r.seek >= body_unsentineled.len);
        const body_base = r.buffer[r.end - body_unsentineled.len ..];
        // It's okay to overwrite the last byte because we won't be reading
        // any more data from this `Reader` (due to Connection: close)
        body_base[body_unsentineled.len] = 0;
        const body = body_base[0..body_unsentineled.len :0];

        return .{
            .head = head,
            .meta = meta,
            .body = body,
            .writer = options.writer,
        };
    }

    pub const Head = struct {
        method: Method,
        target: []u8,
        version: Version,

        pub const Target = struct {
            path: []const u8,
            query: []const u8,
        };

        pub fn splitTarget(head: *const Head) Target {
            const path, const query = mem.cutScalar(u8, head.target, '?') orelse
                return .{ .path = head.target, .query = "" };

            return .{ .path = path, .query = query };
        }

        fn receive(reader: *Io.Reader, target_buffer: []u8) ReceiveError!Head {
            const line = try takeLine(reader);
            var parts = mem.tokenizeScalar(u8, line, ' ');
            const method = parts.next() orelse return error.HttpHeadersUnexpected;
            const target_unowned = parts.next() orelse return error.HttpHeadersUnexpected;
            const version = parts.next() orelse return error.HttpHeadersUnexpected;
            if (parts.next() != null) return error.HttpHeadersUnexpected;

            if (target_unowned.len > target_buffer.len) return error.HttpRequestTargetOversize;
            const target = target_buffer[0..target_unowned.len];
            @memcpy(target, target_unowned);

            return .{
                .method = stringToEnum(Method, method) orelse return error.HttpHeadersUnexpected,
                .target = target,
                .version = stringToEnum(Version, version) orelse return error.HttpHeadersUnexpected,
            };
        }
    };

    pub const Meta = struct {
        content_length: u32,
        client_public_key: ?ClientPublicKey,

        pub const ClientPublicKey = struct {
            der: [len]u8,
            const len = 91;

            fn fromBase64(string: []const u8) ?ClientPublicKey {
                const size = std.base64.standard.Decoder.calcSizeForSlice(string) catch return null;
                if (size != len) return null;
                var result: ClientPublicKey = undefined;
                std.base64.standard.Decoder.decode(&result.der, string) catch return null;
                return result;
            }
        };

        fn readHeaders(reader: *Io.Reader) ReceiveError!Meta {
            var meta: Meta = .{
                .content_length = 0,
                .client_public_key = null,
            };

            while (try Header.take(reader)) |header| {
                switch (header.tag orelse continue) {
                    .content_length => {
                        meta.content_length = std.fmt.parseInt(u32, header.value, 10) catch
                            return error.HttpHeadersUnexpected;
                    },
                    .client_public_key => {
                        meta.client_public_key = ClientPublicKey.fromBase64(header.value) orelse
                            return error.HttpHeadersUnexpected;
                    },
                }
            }

            return meta;
        }
    };

    pub const RespondOptions = struct {
        status: Status = .ok,
        content_type: []const u8 = "text/plain",
    };

    fn beginResponse(
        request: *const Request,
        options: RespondOptions,
    ) Io.Writer.Error!Response {
        const w = request.writer;
        try w.print(
            "HTTP/1.1 {d} {s}\r\n" ++
                "Content-Type: {s}\r\n" ++
                "Connection: close\r\n" ++
                "\r\n",
            .{ options.status, Status.reason_phrases.get(options.status), options.content_type },
        );

        return .{ .writer = w };
    }

    pub fn respondPlainStatus(request: *const Request, status: Status) Io.Writer.Error!void {
        const response = try request.beginResponse(.{ .status = status });
        try response.print("{s}", .{Status.reason_phrases.get(status)});
    }

    pub fn respondString(
        request: *const Request,
        options: RespondOptions,
        string: []const u8,
    ) Io.Writer.Error!void {
        const response = try request.beginResponse(options);
        try response.print("{s}", .{string});
    }

    pub fn respondJson(request: *const Request, json: anytype) Io.Writer.Error!void {
        const response = try request.beginResponse(.{
            .status = .ok,
            .content_type = "application/json",
        });
        try response.print("{f}", .{std.json.fmt(json, .{})});
    }
};

const Response = struct {
    writer: *Io.Writer,

    fn print(
        response: Response,
        comptime fmt: []const u8,
        args: anytype,
    ) Io.Writer.Error!void {
        try response.writer.print(fmt, args);
        try response.writer.flush();
    }
};

pub const Method = enum {
    GET,
    POST,
};

pub const Status = enum(u16) {
    ok = 200,
    bad_request = 400,
    not_found = 404,
    internal_server_error = 500,

    const reason_phrases: std.EnumArray(Status, []const u8) = .init(.{
        .ok = "OK",
        .bad_request = "Bad Request",
        .not_found = "Not Found",
        .internal_server_error = "Internal Server Error",
    });
};

pub const Version = enum {
    @"HTTP/1.0",
    @"HTTP/1.1",
};

const Header = struct {
    tag: ?Tag,
    value: []const u8,

    const Tag = enum {
        content_length,
        client_public_key,
    };

    const tags: std.StaticStringMapWithEql(
        Tag,
        std.static_string_map.eqlAsciiIgnoreCase,
    ) = .initComptime(&.{
        .{ "content-length", .content_length },
        .{ "Lys-Client-Pub", .client_public_key },
    });

    fn take(reader: *Io.Reader) Request.ReceiveError!?Header {
        const line = try takeLine(reader);
        if (line.len == 0) return null;

        const tag_string, const value_untrimmed = mem.cutScalar(u8, line, ':') orelse
            return error.HttpHeadersUnexpected;

        return .{
            .tag = tags.get(tag_string),
            .value = mem.trimStart(u8, value_untrimmed, " "),
        };
    }
};

fn takeLine(reader: *Io.Reader) Io.Reader.DelimiterError![]u8 {
    while (true) {
        const buffered = reader.buffered();
        if (mem.find(u8, buffered, "\r\n")) |line_end_index| {
            defer reader.toss(line_end_index + "\r\n".len);
            return buffered[0..line_end_index];
        }

        if (buffered.len == reader.buffer.len) return error.StreamTooLong;
        try reader.fillMore();
    }
}
