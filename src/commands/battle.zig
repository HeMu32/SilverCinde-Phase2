const std = @import("std");
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const tables = roze.tables;
const Session = roze.Session;
const protobuf = roze.protobuf;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;
const log = std.log.scoped(.@"roze-battle");

fn battleTypeInt(value: ?gen.EBattleType) i32 {
    return if (value) |v| @intFromEnum(v) else -1;
}

fn battleResultInt(value: ?gen.EBattleResultType) i32 {
    return if (value) |v| @intFromEnum(v) else -1;
}

pub fn CS_ENTER_BATTLE(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Enter_Battle.Decoded);
    log.info("battle enter type={d} field={d} inst_id={d} play_id={d} monster_from_type={any}", .{
        battleTypeInt(request.battle_type),
        request.battle_field_id,
        request.battle_inst_id,
        request.battle_play_id,
        request.monster_from_type,
    });
    try session.send(.SC_ENTER_BATTLE, gen.SC_Enter_Battle{
        .battle_uid = (@as(u64, request.battle_field_id) << 32) | request.battle_inst_id,
        .battle_type = request.battle_type,
        .battle_field_id = request.battle_field_id,
        .random_seed = @truncate(@as(u64, @bitCast(session.time.toMilliseconds()))),
    });
}

pub fn CS_START_BATTLE(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Start_Battle.Decoded);
    log.info("battle start uid={d} type={d} field={d} key={d}", .{
        request.battle_uid,
        battleTypeInt(request.battle_type),
        request.battle_field_id,
        request.battle_key,
    });
    try session.send(.SC_START_BATTLE, gen.SC_Start_Battle{
        .battle_uid = request.battle_uid,
        .battle_type = request.battle_type,
        .battle_field_id = request.battle_field_id,
    });
}

pub fn CS_LEAVE_BATTLE(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Leave_Battle.Decoded);
    var end_block_id: u64 = 0;
    var end_play_time: u32 = 0;
    if (request.battle_end_info) |info| {
        end_block_id = info.block_id;
        end_play_time = info.play_time;
    }
    log.info("battle leave uid={d} type={d} field={d} result={d} play_id={d} key={d} end_block_id={d} play_time={d}", .{
        request.battle_uid,
        battleTypeInt(request.battle_type),
        request.battle_field_id,
        battleResultInt(request.battle_result),
        request.battle_play_id,
        request.battle_key,
        end_block_id,
        end_play_time,
    });
    try session.send(.SC_LEAVE_BATTLE, gen.SC_Leave_Battle{
        .battle_uid = request.battle_uid,
        .battle_type = request.battle_type,
        .battle_field_id = request.battle_field_id,
        .battle_result = request.battle_result,
        .extra_info = null,
    });
}

pub fn CS_CLEAR_BATTLE_DATA_REQ(session: *Session) !void {
    const request = session.decodeBody(gen.CS_Clear_Battle_Data_Req.Decoded) catch |err| {
        log.warn("CS_CLEAR_BATTLE_DATA_REQ decode failed: {t}", .{err});
        return;
    };
    var keys = request.battle_keys;
    var key_count: usize = 0;
    while (keys.next() catch null) |_| {
        key_count += 1;
        if (key_count > 1024) break;
    }
    log.info("clear battle data clear_all={} battle_keys={d}", .{
        request.clear_all,
        key_count,
    });
    try session.send(.SC_CLEAR_BATTLE_DATA_RSP, gen.SC_Clear_Battle_Data_Rsp{
        .result = 0,
        .remaining_count = 0,
    });
}

pub fn CS_REQ_CHECK_TELEPORT(session: *Session) !void {
    const request = session.decodeBody(gen.CS_Req_Check_Teleport.Decoded) catch |err| {
        log.warn("CS_REQ_CHECK_TELEPORT decode failed: {t}", .{err});
        return;
    };
    if (request.location) |loc| {
        log.info("check teleport teleport_id={d} location=({d},{d},{d})", .{
            request.teleport_id,
            loc.x,
            loc.y,
            loc.z,
        });
    } else {
        log.info("check teleport teleport_id={d} location=none", .{request.teleport_id});
    }
    try session.send(.SC_RES_CHECK_TELEPORT, gen.SC_Res_Check_Teleport{
        .teleport_id = request.teleport_id,
        .result = 0,
    });
}

pub fn CS_GET_BATTLE_DATA_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Get_Battle_Data_Req.Decoded);
    log.info("get battle data request key={d} has_play_data={}", .{ request.battle_key, request.play_data != null });
    var play_data = request.play_data orelse
        return session.send(.SC_GET_BATTLE_DATA_RSP, gen.SC_Get_Battle_Data_Rsp{ .result = 1 });
    log.info("get battle data play type={d} id={d}", .{
        play_data.type,
        play_data.id,
    });

    var monsters_buffer: [128]i32 = undefined;
    const monsters = try play_data.monsters.toSlice(&monsters_buffer) orelse
        return session.send(.SC_GET_BATTLE_DATA_RSP, gen.SC_Get_Battle_Data_Rsp{ .result = 1 });
    log.info("get battle data monsters=[{any}]", .{monsters});

    var attr_ids_buffer: [128]u32 = undefined;
    const attr_ids = try play_data.attr_ids.toSlice(&attr_ids_buffer) orelse
        return session.send(.SC_GET_BATTLE_DATA_RSP, gen.SC_Get_Battle_Data_Rsp{ .result = 1 });
    log.info("get battle data attr_ids=[{any}]", .{attr_ids});

    var battle_data_buffer: [128]gen.PBBattleData = undefined;
    var battle_data: std.ArrayList(gen.PBBattleData) = .initBuffer(&battle_data_buffer);

    const buffer_size = pack.battle_data_buffer_size;
    const buffer_alignment = pack.battle_data_buffer_alignment;
    var fight_attr_buffers: [128][buffer_size]u8 align(buffer_alignment) = undefined;

    for (attr_ids, fight_attr_buffers[0..attr_ids.len]) |attr_id, *data_buffer| {
        var row = dummy_battle_data;
        row.monster_id = @bitCast(attr_id);
        const data = protobuf.pack.battleDataRow(data_buffer, &row, .{
            .world_id = session.world_id,
            .role_id = session.role_id,
            .attr_id = attr_id,
        });

        battle_data.appendAssumeCapacity(.{
            .attr_id = attr_id,
            .data = data,
        });
    }

    try session.send(.SC_GET_BATTLE_DATA_RSP, gen.SC_Get_Battle_Data_Rsp{
        .battle_key = request.battle_key,
        .play_data = .{
            .type = play_data.type,
            .id = play_data.id,
            .monsters = monsters,
        },
        .data = battle_data.items,
    });
    log.info("SC_GET_BATTLE_DATA_RSP key={d} play_type={d} play_id={d} rows={d}", .{
        request.battle_key,
        play_data.type,
        play_data.id,
        battle_data.items.len,
    });
}

const dummy_battle_data: gen.SpMonsterFightAttributeRow = .{
    .attribute_id = 0, // client doesn't read it
    .monster_id = 36004,
    .attribute_growth_id = 101,
    .max_hp = 931,
    .atk = 26,
    .def = 200,
    .def_element_damage_res = 10000,
    .def_tenacity = 70,
    .max_stun = 4500,
    .atk_slash_spec = 0,
    .atk_strike_spec = 0,
    .atk_pierce_spec = 0,
    .atk_fire_spec = 0,
    .atk_ice_spec = 0,
    .atk_thunder_spec = 0,
    .atk_gravity_spec = 0,
    .atk_radiation_spec = 0,
    .atk_burst_spec = 0,
    .def_blood_element_silver = 0,
    .def_blood_element_black_iron = 0,
    .def_blood_element_fire = 0,
    .def_blood_element_ice = 0,
    .def_blood_element_thunder = 0,
    .def_blood_element_gravity = 0,
    .def_blood_element_radiation = 0,
    .stagger_max = 999999999,
    .stagger_recovery_delay = 5,
    .stagger_recovery_rate = 2000,
    .stagger_protection_time = 0,
    .stagger_trigger_count = 4,
    .counterattack_max = 5,
    .counterattack_recovery_delay = 2000,
    .counterattack_recovery_rate = 0,
    .counterattack_protection_time = 1,
    .counterattack_multiplier = 1500,
    .def_abn_elem_threshold = 0,
    .atk_pursue_scale_damage = 0,
    .def_pursue_scale_damage_sub = 0,
    .atk_pursue_damage = 0,
    .def_pursue_damage_sub = 2,
};
