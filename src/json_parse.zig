//! Zero-copy and zero-allocation JSON parsing.
const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;

pub const Error = error{
    /// Check `diagnostics` for more info.
    JsonParseFailed,
};

pub const Options = struct {
    /// Mutability is required for unescaping strings in-place.
    /// Zero-termination is for efficient branching in tokenizer.
    source: [:0]u8,
    /// Populated when `error.JsonParseFailed` is returned.
    diagnostics: *Diagnostics,
};

pub const Diagnostics = union(enum) {
    unexpected_token: Token.Kind,
    unexpected_field: []const u8,
    missing_field: []const u8,
    unescape: void,
    trailing_garbage: void,

    pub fn format(diag: *const Diagnostics, w: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (diag.*) {
            .unexpected_token => |token_kind| try w.print("unexpected token: {t}", .{token_kind}),
            .unexpected_field => |field_name| try w.print("unexpected field: {q}", .{field_name}),
            .missing_field => |field_name| try w.print("missing field: {q}", .{field_name}),
            // We cannot really report the string itself because the escaping is destructive.
            .unescape => try w.print("failed to unescape a string", .{}),
            .trailing_garbage => try w.print("trailing garbage bytes encountered", .{}),
        }
    }

    const Tag = @typeInfo(Diagnostics).@"union".tag_type.?;

    fn fail(
        diag: *Diagnostics,
        comptime tag: Tag,
        data: @FieldType(Diagnostics, @tagName(tag)),
    ) Error {
        diag.* = @unionInit(Diagnostics, @tagName(tag), data);
        return error.JsonParseFailed;
    }
};

pub fn fromSlice(comptime Struct: type, options: Options) Error!Struct {
    const Field = std.meta.FieldEnum(Struct);
    var set_fields: [@typeInfo(Struct).@"struct".field_names.len]bool = @splat(false);
    var result: Struct = undefined;

    var t: Tokenizer = .init(options.source);

    const State = union(enum) {
        start,
        object_start,
        object_continuation,
        field_value: Field,
        field_end,
    };

    const diag = options.diagnostics;
    state: switch (@as(State, .start)) {
        .start => {
            _ = try t.expect(.open_curly, diag);
            continue :state .object_start;
        },
        .object_start => {
            const token = t.next();
            switch (token.kind) {
                .close_curly => {}, // We're done
                .string => {
                    _ = try t.expect(.colon, diag);
                    const field_name = unescape(token.get(t.source)) orelse
                        return diag.fail(.unescape, {});
                    const field_tag = std.meta.stringToEnum(Field, field_name) orelse
                        return diag.fail(.unexpected_field, field_name);
                    continue :state .{ .field_value = field_tag };
                },
                else => |kind| return diag.fail(.unexpected_token, kind),
            }
        },
        .object_continuation => {
            const string = try t.expect(.string, diag);
            _ = try t.expect(.colon, diag);
            const field_name = unescape(string.get(t.source)) orelse
                return diag.fail(.unescape, {});
            const field_tag = std.meta.stringToEnum(Field, field_name) orelse
                return diag.fail(.unexpected_field, field_name);

            continue :state .{ .field_value = field_tag };
        },
        .field_value => |field_tag| {
            // Currently, only string fields are supported.
            const string = try t.expect(.string, diag);
            const value_unescaped = unescape(string.get(t.source)) orelse
                return diag.fail(.unescape, {});

            switch (field_tag) {
                inline else => |field_comptime| {
                    @field(result, @tagName(field_comptime)) = value_unescaped;
                    set_fields[@backingInt(field_comptime)] = true;
                },
            }

            continue :state .field_end;
        },
        .field_end => switch (t.next().kind) {
            .close_curly => {}, // We're done
            .comma => continue :state .object_continuation,
            else => |kind| return diag.fail(.unexpected_token, kind),
        },
    }

    for (set_fields, @typeInfo(Struct).@"struct".field_names) |field_is_set, field_name| {
        if (!field_is_set) return diag.fail(.missing_field, field_name);
    }

    if (t.next().kind != .eof) return diag.fail(.trailing_garbage, {});
    return result;
}

test fromSlice {
    const Struct = struct {
        red_rose: [:0]const u8,
        reversed: [:0]const u8,
        extra: [:0]u8,
    };

    const Extra = struct {
        doro: [:0]const u8,
    };

    const source =
        \\{
        \\    "red_rose": "doro",
        \\    "reversed": "rooms",
        \\    "extra": "{\n\t\"doro\": \":red_rose_doro:\"\n}"
        \\}
    ;

    var source_mut: [source.len:0]u8 = source.*;

    var diag: Diagnostics = undefined;
    const @"struct" = try fromSlice(Struct, .{
        .source = &source_mut,
        .diagnostics = &diag,
    });
    try std.testing.expectEqualSlices(u8, @"struct".red_rose, "doro");
    try std.testing.expectEqualSlices(u8, @"struct".reversed, "rooms");

    const extra = try fromSlice(Extra, .{
        .source = @"struct".extra,
        .diagnostics = &diag,
    });
    try std.testing.expectEqualSlices(u8, extra.doro, ":red_rose_doro:");
}

const Token = struct {
    kind: Kind,
    start: u32,
    end: u32,

    const Kind = enum {
        open_curly,
        close_curly,
        comma,
        colon,
        string,
        eof,
        invalid,
    };

    fn get(t: Token, source: [:0]u8) []u8 {
        return source[t.start..t.end];
    }
};

const Tokenizer = struct {
    source: [:0]u8,
    pos: u32,

    fn init(source: [:0]u8) Tokenizer {
        return .{
            .source = source,
            .pos = 0,
        };
    }

    fn expect(t: *Tokenizer, expected: Token.Kind, diag: *Diagnostics) Error!Token {
        const token = t.next();
        if (token.kind != expected) return diag.fail(.unexpected_token, token.kind);
        return token;
    }

    fn next(t: *Tokenizer) Token {
        var token: Token = .{
            .kind = .invalid,
            .start = t.pos,
            .end = t.pos,
        };

        state: switch (State.start) {
            .start => switch (t.source[t.pos]) {
                0 => token.kind = .eof,
                '{' => {
                    t.pos += 1;
                    token.kind = .open_curly;
                },
                '}' => {
                    t.pos += 1;
                    token.kind = .close_curly;
                },
                ',' => {
                    t.pos += 1;
                    token.kind = .comma;
                },
                ':' => {
                    t.pos += 1;
                    token.kind = .colon;
                },
                ' ', '\n', '\r', '\t' => {
                    t.pos += 1;
                    token.start += 1;
                    token.end += 1;
                    continue :state .start;
                },
                '"' => {
                    token.kind = .string;
                    t.pos += 1;
                    continue :state .string;
                },
                else => {
                    token.kind = .invalid;
                },
            },
            .string => switch (t.source[t.pos]) {
                0 => token.kind = .invalid,
                '"' => {
                    t.pos += 1;
                    token.end = t.pos;
                },
                '\\' => {
                    t.pos += 1;
                    continue :state .escape;
                },
                else => {
                    t.pos += 1;
                    continue :state .string;
                },
            },
            .escape => switch (t.source[t.pos]) {
                0 => token.kind = .invalid,
                else => {
                    // Only simple escape sequences (that consist of one char) are supported.
                    t.pos += 1;
                    continue :state .string;
                },
            },
        }

        return token;
    }

    const State = enum {
        start,
        string,
        escape,
    };
};

/// Unescapes string in-place. Removes quotes themselves as well.
/// Because the result is always smaller than input, there is space for a sentinel.
fn unescape(escaped: []u8) ?[:0]u8 {
    const unescaped = escaped;
    var unescaped_i: usize = 0;
    var escaped_i: usize = 0;

    const State = enum {
        start,
        string,
        escape,
    };

    // No boundary checks because we expect `escaped` to be well-formed,
    // the tokenizer has already validated everything.
    state: switch (State.start) {
        .start => {
            assert(escaped[escaped_i] == '"');
            escaped_i += 1;
            continue :state .string;
        },
        .string => switch (escaped[escaped_i]) {
            '\\' => {
                escaped_i += 1;
                continue :state .escape;
            },
            '"' => {
                // We're done here.
                escaped_i += 1;
                assert(escaped_i == escaped.len);
            },
            else => |char| {
                unescaped[unescaped_i] = char;
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
        },
        .escape => switch (escaped[escaped_i]) {
            'n' => {
                unescaped[unescaped_i] = '\n';
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
            'r' => {
                unescaped[unescaped_i] = '\r';
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
            't' => {
                unescaped[unescaped_i] = '\t';
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
            '"' => {
                unescaped[unescaped_i] = '"';
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
            '\\' => {
                unescaped[unescaped_i] = '\\';
                unescaped_i += 1;
                escaped_i += 1;
                continue :state .string;
            },
            else => return null,
        },
    }

    assert(unescaped_i < escaped.len); // at least one '"' must get eliminated

    // Sentinel it so the caller can call parse on it in case it's a nested json string.
    unescaped[unescaped_i] = 0;
    return unescaped[0..unescaped_i :0];
}

test Tokenizer {
    try testTokenizer("{}", &.{ .open_curly, .close_curly });
    try testTokenizer(
        \\{"red_rose": "doro"}
    , &.{ .open_curly, .string, .colon, .string, .close_curly });
    try testTokenizer(
        \\{
        \\    "red_rose\t\n": "doro\r\n",
        \\    "\"reversed\"": "\\rooms"
        \\}
    , &.{ .open_curly, .string, .colon, .string, .comma, .string, .colon, .string, .close_curly });
}

fn testTokenizer(comptime source: [:0]const u8, expected_kinds: []const Token.Kind) !void {
    var source_mut: [source.len:0]u8 = source[0..source.len].*;
    var t: Tokenizer = .init(&source_mut);
    var i: usize = 0;

    while (i < expected_kinds.len) : (i += 1) {
        const token = t.next();
        try std.testing.expectEqual(expected_kinds[i], token.kind);
    }

    try std.testing.expectEqual(.eof, t.next().kind);
}

test unescape {
    try testUnescape("\\r", "\r");
    try testUnescape("\\\\n", "\\n");
    try testUnescape(
        \\{\n    \"red_rose\": \"doro\"\n}
    ,
        \\{
        \\    "red_rose": "doro"
        \\}
    );
}

fn testUnescape(comptime escaped: []const u8, expected_unescaped: []const u8) !void {
    var escaped_mut: [escaped.len + 2]u8 = undefined;
    escaped_mut[0] = '"';
    @memcpy(escaped_mut[1..][0..escaped.len], escaped);
    escaped_mut[escaped.len + 1] = '"';

    const unescaped = unescape(&escaped_mut) orelse return error.Fail;
    try std.testing.expectEqualSlices(u8, expected_unescaped, unescaped);
}
