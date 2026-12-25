const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const crypto = roze.crypto;
const protobuf = roze.protobuf;
const gen = roze.protobuf.gen;
const tables = roze.tables;
const Player = roze.Player;

pub const battle_data_buffer_size: usize = 512;
pub const battle_data_buffer_alignment: usize = 16;

pub fn battleDataRow(
    buffer: *align(battle_data_buffer_alignment) [battle_data_buffer_size]u8,
    row: *const gen.SpMonsterFightAttributeRow,
    encrypt_options: crypto.battle.EncryptOptions,
) []u8 {
    const row_encoding_len = protobuf.encodingLength(gen.SpMonsterFightAttributeRow, row);
    mem.writeInt(u32, buffer[0..4], @intCast(row_encoding_len), .little);
    var writer: std.Io.Writer = .fixed(buffer[4..][0..row_encoding_len]);
    protobuf.encode(gen.SpMonsterFightAttributeRow, row, &writer) catch |err| switch (err) {
        error.WriteFailed => unreachable,
    };

    const data_len_aligned = mem.alignForward(
        usize,
        4 + row_encoding_len,
        crypto.battle.block_size_max,
    );
    const data_aligned = buffer[0..data_len_aligned];
    roze.crypto.battle.encrypt(data_aligned, encrypt_options);

    return data_aligned;
}

pub const TeamMemberBuffer = [Player.CharacterTeam.slot_count]gen.TeamMemberData;

pub fn teamMembers(
    buffer: *TeamMemberBuffer,
    slots: *const [4]?Player.Character,
) []gen.TeamMemberData {
    var team_members: ArrayList(gen.TeamMemberData) = .initBuffer(buffer);

    for (slots, 1..) |*char_maybe, member_slot_id| if (char_maybe.*) |*char| {
        team_members.appendAssumeCapacity(.{
            .member_slot_id = @intCast(member_slot_id),
            .inst_id = char.id,
        });
    };

    return team_members.items;
}

pub const AttribDataLists = struct {
    character: ArrayList(gen.PBCharacterAttribData),
    elem: ArrayList(AttribDataElemBuffer),

    pub fn Buffers(comptime n: usize) type {
        return struct {
            character: [n]gen.PBCharacterAttribData,
            elem: [n]AttribDataElemBuffer,

            pub fn toLists(buffers: *@This()) AttribDataLists {
                return .{
                    .character = .initBuffer(&buffers.character),
                    .elem = .initBuffer(&buffers.elem),
                };
            }
        };
    }
};

pub const AttribDataElemBuffer = [Attr.count]gen.PBAttribDataElem;

pub fn attributeData(
    character: *const Player.Character,
    attrs_buffer: *AttribDataElemBuffer,
) []const gen.PBAttribDataElem {
    var attrs: ArrayList(gen.PBAttribDataElem) = .initBuffer(attrs_buffer);

    const develop_attr = tables.develop_attributes.get(character.id) orelse return &.{};
    const level_up_template = tables.getLevelUpTemplate(.{
        .level = character.level,
        .break_level = character.break_level,
    }) orelse return &.{};

    const hp_scale: i32 = @intCast(level_up_template.scale_maxhp);

    inline for (@typeInfo(tables.P_DevelopAttribute).@"struct".field_names[1..]) |attr_name| {
        const attrib_type = @field(Attr, attr_name);
        const base_value: i32 = @field(develop_attr, attr_name);

        const scale_value: i32 = switch (attrib_type) {
            .maxhp => hp_scale,
            .atk => @intCast(level_up_template.scale_atk),
            .def => @intCast(level_up_template.scale_def),
            else => 1,
        };

        attrs.appendAssumeCapacity(.{
            .attrib_type = @backingInt(attrib_type),
            .total_base = base_value * scale_value,
            .total_multi = 0,
            .total_add = 0,
        });
    }
    attrs.appendAssumeCapacity(.{
        .attrib_type = @backingInt(Attr.hp),
        .total_base = develop_attr.maxhp * hp_scale,
        .total_multi = 0,
        .total_add = 0,
    });
    return attrs.items;
}

pub fn teamMemberAttributes(
    buffers: *AttribDataLists.Buffers(Player.CharacterTeam.slot_count),
    members: *const [Player.CharacterTeam.slot_count]?Player.Character,
) []const gen.PBCharacterAttribData {
    var lists = buffers.toLists();
    for (members) |*char_maybe| if (char_maybe.*) |*char| {
        const attr_buffer = lists.elem.addOneAssumeCapacity();
        lists.character.appendAssumeCapacity(.{
            .inst_id = char.id,
            .attrib_data = attributeData(char, attr_buffer),
        });
    };

    return lists.character.items;
}

pub const Attr = enum(i32) {
    pub const count = @typeInfo(Attr).@"enum".field_names.len;

    maxhp = 101,
    atk = 102,
    def = 103,
    atk_critical_chance = 104,
    atk_critical_damage = 105,
    def_critical_damage_res = 106,
    blood_absorption_efficiency = 107,
    atk_heal_add_rate = 108,
    def_heal_add_rate = 109,
    atk_ignore_target_defence = 110,
    atk_body_part_break_add_rate = 113,
    atk_slash_spec = 121,
    atk_strike_spec = 122,
    atk_pierce_spec = 123,
    atk_fire_spec = 131,
    atk_ice_spec = 132,
    atk_thunder_spec = 133,
    atk_gravity_spec = 134,
    atk_radiation_spec = 135,
    atk_silver_spec = 136,
    atk_blackiron_spec = 137,
    atk_normal_spec = 138,
    atk_burst_spec = 141,
    atk_pursue_break_def = 1164,
    atk_pursue_catalyst = 1165,
    atk_abn_elem_master = 1171,
    atk_fire_damage_add_rate = 311,
    atk_ice_damage_add_rate = 313,
    atk_thunder_damage_add_rate = 315,
    atk_gravity_damage_add_rate = 317,
    atk_radiation_damage_add_rate = 319,
    atk_silver_damage_add_rate = 327,
    atk_black_iron_damage_add_rate = 329,
    liquid_absorb_rate = 1149,
    atk_abn_elem_accum_efficiency = 1185,
    atk_non_break_damage = 1207,
    atk_abn_critical_chance = 1204,
    atk_abn_critical_damage = 1205,
    horse_stamina_cost_modifier = 1220,

    hp = 1001,
    permanent_liquid = 1150,
};
