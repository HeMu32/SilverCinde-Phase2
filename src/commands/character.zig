const std = @import("std");
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const tables = roze.tables;
const Session = roze.Session;
const protobuf = roze.protobuf;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;

pub fn CS_REQ_CHARACTER_LIST(session: *Session) !void {
    var character_data_buffer: [Player.Character.count_max]gen.CharacterData = undefined;
    var character_data_list: ArrayList(gen.CharacterData) = .initBuffer(&character_data_buffer);

    var characters = session.player.characters();
    while (characters.next()) |character| {
        character_data_list.appendAssumeCapacity(.{
            .inst_id = character.id,
            .character_id = character.id,
            .level = character.level,
            .break_level = character.break_level,
        });
    }

    try session.send(.SC_RES_CHARACTER_LIST, gen.SC_Character_List_Rsp{
        .list = character_data_list.items,
    });
}
