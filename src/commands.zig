const namespaces: []const type = &.{
    @import("commands/login.zig"),
    @import("commands/map.zig"),
    @import("commands/stub.zig"),
    @import("commands/character_team.zig"),
    @import("commands/battle.zig"),
    @import("commands/character.zig"),
    @import("commands/attrib.zig"),
    @import("commands/task.zig"),
    @import("commands/temp_team.zig"),
};

const roze = @import("roze.zig");
const diag = @import("diag.zig");
const Session = roze.Session;
const EClientServerCmds = roze.protobuf.gen.EClientServerCmds;
const log = std.log.scoped(.@"roze-cmd");
const std = @import("std");

const cmd_count: u32 = @intCast(@backingInt(EClientServerCmds.CS_CMD_MAX) + 1);
const handlers: *const [cmd_count]?*const fn (*Session) Session.Error!void = handlers: {
    var array: [cmd_count]?*const fn (*Session) Session.Error!void = @splat(null);

    @setEvalBranchQuota(namespaces.len);
    for (namespaces) |namespace| {
        const decl_names = @typeInfo(namespace).@"struct".decl_names;
        @setEvalBranchQuota(decl_names.len);
        for (decl_names) |decl_name| {
            const cmd = @field(EClientServerCmds, decl_name);
            const index: u32 = @intCast(@backingInt(cmd));
            if (array[index] != null) @compileError("duplicated handler for " ++ @tagName(cmd));
            array[index] = &@field(namespace, decl_name);
        }
    }

    const final = array;
    break :handlers &final;
};

/// Returns `false` if received command has no matching handler.
pub fn execute(session: *Session) Session.Error!bool {
    const index = session.message_head.cmd;
    if (index < 0 or index >= handlers.len) return false;
    diag.bumpRxCmd();
    if (std.enums.fromInt(EClientServerCmds, session.message_head.cmd)) |id| {
        log.info("<- {t} ({d}) len={d}", .{ id, index, session.message_body.len });
    } else {
        log.info("<- illegal cmd {d} len={d}", .{ index, session.message_body.len });
    }
    log.debug("  head version={d} cmd={d} body_hex={x}", .{
        session.message_head.version,
        index,
        session.message_body,
    });
    const handler = handlers[@intCast(index)] orelse return false;
    try handler(session);
    return true;
}
