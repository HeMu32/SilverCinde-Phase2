time: std.Io.Timestamp,
message_head: protobuf.gen.CSMsgHead.Decoded,
message_body: []const u8,
connection: *SilverConnectionTcp,
role_id: u32,
world_id: u32,
player: roze.Player,

const Session = @This();
const std = @import("std");
const Allocator = std.mem.Allocator;
const roze = @import("roze.zig");
const protobuf = roze.protobuf;
const SilverConnectionTcp = roze.SilverConnectionTcp;
const EClientServerCmds = protobuf.gen.EClientServerCmds;

pub const SendError = SilverConnectionTcp.SendError || Allocator.Error;

pub const Error = SendError || DecodeBodyError;

pub fn send(
    session: *Session,
    cmd_id: EClientServerCmds,
    message_pb: anytype,
) SendError!void {
    try session.connection.sendProto(cmd_id, message_pb);
}

pub const DecodeBodyError = protobuf.DecodeError;

pub fn decodeBody(session: *const Session, comptime Message: type) DecodeBodyError!Message {
    return try protobuf.decode(Message, session.message_body);
}
