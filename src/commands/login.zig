const std = @import("std");

const roze = @import("../roze.zig");
const Player = roze.Player;
const Session = roze.Session;
const gen = roze.protobuf.gen;

const pak_keys: []const []const gen.PakKey = @import("pak_keys");
const task_state = @import("../task_state.zig");

pub fn CS_PAK_KEY_QUERY(session: *Session) !void {
    for (pak_keys, 0..) |slice, index| {
        try session.send(.SC_PAK_KEY_NTF, gen.SC_Pak_Key_Ntf{
            .is_finished = index == pak_keys.len - 1,
            .pak_keys = slice,
        });
    }
}

pub fn CS_ROLE_LOGIN(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Role_Login.Decoded);
    std.log.scoped(.@"roze-login").info("role login request role_id={d}", .{request.role_id});
    try session.send(.SC_ROLE_LOGIN, gen.SC_Role_Login{
        .map_id = Player.default_map_id,
        .current_savepoint = 0,
        .game_svr_url = "",
        .port = 0,
        .today_first_login = true,
        .is_inited_name = true,
        .login_id = 1,
    });
}

pub fn CS_ENTER_MAP(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Enter_Map.Decoded);
    std.log.scoped(.@"roze-login").info("enter map request role_id={d} map_id={d} map_type={any} teleport_id={d} savepoint_id={d} next_return_pos={any}", .{
        request.role_id,
        request.map_id,
        request.map_type,
        request.teleport_id,
        request.savepoint_id,
        request.next_return_pos,
    });

    // Boss/quest maps such as 901001001001 have no savepoint; spawn at the
    // map's DefaultPos instead of the stored open-world savepoint.
    const current_savepoint: u64 = 0;
    try session.send(.SC_MAP_READY_NTF, gen.SC_Map_Ready_Ntf{
        .map_id = request.map_id,
        .teleport_id = request.teleport_id,
        .current_savepoint = current_savepoint,
        .savepoint_id = current_savepoint,
        .unlocked_savepoints = &.{},
        .unlocked_teleport_id_list = &.{},
        .born_pos_type = .ENM_BORN_DEFAULT_POS,
    });

    const time = session.player.currentTime();
    try session.send(.SC_ENTER_MAP, gen.SC_Enter_Map{
        .role_id = session.role_id,
        .map_id = request.map_id,
        .teleport_id = request.teleport_id,
        .savepoint_id = current_savepoint,
        .map_info = .{
            .current_gametime = time.minutes,
            .current_weather = @backingInt(time.weather),
        },
    });
}

pub fn CS_FIN_ENTER_MAP(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Fin_Enter_Map.Decoded);
    std.log.scoped(.@"roze-login").info("fin enter map request role_id={d} map_id={d} map_type={any}", .{
        request.role_id,
        request.map_id,
        request.map_type,
    });
    const time = session.player.currentTime();
    var task_buffer: [1]gen.TaskData = undefined;
    const task_data = task_state.playerTaskData(&task_buffer);
    task_state.logPlayerTaskData("SC_FIN_ENTER_MAP.task_data", task_data);

    try session.send(.SC_FIN_ENTER_MAP, gen.SC_Fin_Enter_Map{
        .role_id = request.role_id,
        .map_id = request.map_id,
        .unlocked_savepoints = &.{},
        .unlocked_teleport_id_list = &.{},
        .current_savepoint = 0,
        .world_map_id = Player.default_map_id,
        .born_pos_type = .ENM_BORN_DEFAULT_POS,
        .task_data = task_data,
        .role_info = .{
            .base_info = .{
                .role_id = session.role_id,
                .role_name = "xeondev",
                .gender = .ENM_GENDER_FEMALE,
                .player_attr = &.{
                    .{
                        .attr_type = @backingInt(gen.PlayerAttrType.ENM_PLAYER_ATTR_COIN),
                        .value = .{ .value_uint32 = 1337 },
                    },
                    .{
                        .attr_type = @backingInt(gen.PlayerAttrType.ENM_PLAYER_ATTR_SATIETY),
                        .value = .{ .value_uint32 = 100 },
                    },
                    .{
                        .attr_type = @backingInt(gen.PlayerAttrType.ENM_PLAYER_ATTR_STAMINA_CUR),
                        .value = .{ .value_uint32 = 100 },
                    },
                    .{
                        .attr_type = @backingInt(gen.PlayerAttrType.ENM_PLAYER_ATTR_STAMINA_FULLTIME),
                        .value = .{ .value_uint32 = 100 },
                    },
                },
                .role_name_inited = true,
                .level_data = .{
                    .world_level_max = Player.default_world_level,
                    .world_level_cur = Player.default_world_level,
                    .team_level = Player.default_team_level,
                    .team_exp = 0,
                },
            },
            .map_info = .{
                .current_gametime = time.minutes,
                .current_weather = @backingInt(time.weather),
            },
            .global_conf = .{
                .satiety_limit = 100,
                .stamina_regen_max = 100,
                .stamina_regen_interval = 100,
                .max_silver_creature_cost = 100,
                .max_silver_creature_num = 1,
                .unlock_collection_range = 1,
                .launch_date = "2026-06-06T06:06:06",
                .launch_date_type = 0,
            },
        },
    });
}

pub fn CS_SET_LANGUAGE_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Set_Language_Req.Decoded);
    try session.send(.SC_SET_LANGUAGE_RSP, gen.SC_Set_Language_Rsp{
        .language = request.language,
    });
}
