const std = @import("std");
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const tables = roze.tables;
const Session = roze.Session;
const protobuf = roze.protobuf;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;

pub fn CS_OUTSIDE_ATTRIB_QUERY(session: *Session) !void {
    var buffers: pack.AttribDataLists.Buffers(Player.Character.count_max) = undefined;
    var lists = buffers.toLists();
    var characters = session.player.characters();

    while (characters.next()) |character| {
        const buffer = lists.elem.addOneAssumeCapacity();

        lists.character.appendAssumeCapacity(.{
            .inst_id = character.id,
            .attrib_data = pack.attributeData(&character, buffer),
        });
    }

    try session.send(.SC_OUTSIDE_ATTRIB_QUERY, gen.SC_Outside_Attrib_Query{
        .data = lists.character.items,
    });
}
