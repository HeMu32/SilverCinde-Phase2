const std = @import("std");
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const tables = roze.tables;
const Session = roze.Session;
const protobuf = roze.protobuf;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;
const temp_team = @import("temp_team.zig");

pub fn CS_REQ_SETTING(session: *Session) !void {
    try session.send(.SC_RES_SETTING, gen.SC_Res_Setting{});
}

pub fn CS_UNLOCK_DATA_GET(session: *Session) !void {
    var feature_list: [tables.unlock_features.items.len]gen.UnlockFeatureData = undefined;
    for (&feature_list, tables.unlock_features.items) |*feature_data, *config| {
        feature_data.* = .{
            .feature_id = config.id,
            .is_read = true,
        };
    }

    try session.send(.SC_UNLOCK_DATA_GET, gen.SC_Unlock_Data_Get{
        .unlock_feature_list = &feature_list,
    });
}

pub fn CS_REQ_REDPOINT_LIST(session: *Session) !void {
    try session.send(.SC_RES_REDPOINT_LIST, gen.SC_RedPoint_List{});
}

pub fn CS_LIMIT_GROUP_REQ(session: *Session) !void {
    try session.send(.SC_LIMIT_GROUP_RES, gen.SC_Limit_Group_Res{});
}

pub fn CS_ITEM_BAG_GET_LIST(session: *Session) !void {
    try session.send(.SC_ITEM_BAG_GET_LIST, gen.SC_Item_Bag_Get_List{});
}

pub fn CS_MOTIVE_QUERY(session: *Session) !void {
    try session.send(.SC_MOTIVE_QUERY, gen.SC_Motive_Query{});
}

pub fn CS_TALENT_QUERY(session: *Session) !void {
    try session.send(.SC_TALENT_QUERY, gen.SC_Talent_Query{});
}

pub fn CS_EQUIPMENT_DATA(session: *Session) !void {
    try session.send(.SC_EQUIPMENT_DATA, gen.SC_Equipment_Data{});
}

pub fn CS_CONSTELLATION_QUERY_REQ(session: *Session) !void {
    try session.send(.SC_CONSTELLATION_QUERY_RSP, gen.SC_Constellation_Query_Rsp{});
}

pub fn CS_TMP_CHARACTER_LIST_REQ(session: *Session) !void {
    // PHASE2-ONLY WORKAROUND: advertise the single temporary character used by
    // the phase-2 ChangeTmpTeam action (team 1053, TmpCharacter 100160). The
    // client builds a Trial CharacterData keyed by this inst_id at login.
    const tmp_list = [_]gen.TmpCharacterData{.{
        .inst_id = 900000001,
        .tmp_character_id = 100160,
        .source = 0,
        .attrib_data = &.{},
    }};
    try session.send(.SC_TMP_CHARACTER_LIST_RSP, gen.SC_TmpCharacter_List_Rsp{
        .result = 0,
        .list = &tmp_list,
    });
    std.log.scoped(.@"roze-temp-team").info("tmp character list rsp result=0 count={d} inst_id={d} tmp_character_id={d} source={d}", .{
        tmp_list.len,
        tmp_list[0].inst_id,
        tmp_list[0].tmp_character_id,
        tmp_list[0].source,
    });
}

pub fn CS_CHARACTER_GUIDE_BOOK_REQ(session: *Session) !void {
    try session.send(.SC_CHARACTER_GUIDE_BOOK_RSP, gen.SC_Character_Guide_Book_Rsp{});
}

pub fn CS_CHARACTER_OVERRIDE_LIST_REQ(session: *Session) !void {
    try session.send(.SC_CHARACTER_OVERRIDE_LIST_RSP, gen.SC_Character_Override_List_Rsp{});
}

pub fn CS_MAP_GET_ALL_TARGETS(session: *Session) !void {
    try session.send(.SC_MAP_GET_ALL_TARGETS, gen.SC_Map_Get_All_Targets{});
}

pub fn CS_VEHICLE_DATA_REQ(session: *Session) !void {
    try session.send(.SC_VEHICLE_DATA_RSP, gen.SC_Vehicle_Data_Rsp{
        .equipped = .{
            .uid = 1,
            .id = 1001,
            .skin_id = 201001001,
        },
        .vehicle_data = .{ .owned = &.{.{
            .uid = 1,
            .id = 1001,
            .skin_ids = &.{201001001},
        }} },
    });
}

pub fn CS_VEHICLE_HORSE_PARAM_REQ(session: *Session) !void {
    try session.send(.SC_VEHICLE_HORSE_PARAM_RSP, gen.SC_Vehicle_Horse_Param_Rsp{
        .butler = .{},
    });
}

pub fn CS_WORLD_SKILL_TREE_DATA_REQ(session: *Session) !void {
    const world_skill_tree_nodes = tables.world_skill_tree_nodes.items;
    var horse_mount_tree_buffer: [world_skill_tree_nodes.len]gen.WorldSkillTreeNodeInfo =
        undefined;
    var horse_mount_tree: ArrayList(gen.WorldSkillTreeNodeInfo) = .initBuffer(&horse_mount_tree_buffer);

    for (world_skill_tree_nodes) |*skill_tree_node_config| {
        if (skill_tree_node_config.tree_type == 2) { // 2 - HorseMount
            horse_mount_tree.appendAssumeCapacity(.{
                .node_id = skill_tree_node_config.id,
                .level = 1,
            });
        }
    }

    try session.send(.SC_WORLD_SKILL_TREE_DATA_RSP, gen.SC_WorldSkillTree_Data_Rsp{
        .trees = &.{
            .{
                .tree_type = 2, // 2 - HorseMount
                .nodes = horse_mount_tree.items,
            },
        },
    });
}

pub fn CS_NPC_INTERACT_RECORD_GET_DATA(session: *Session) !void {
    try session.send(.SC_NPC_INTERACT_RECORD_GET_DATA, gen.SC_NpcInteractRecord_Get_Data{});
}

pub fn CS_COMPOSE_GET_RECIPES(session: *Session) !void {
    try session.send(.SC_COMPOSE_GET_RECIPES, gen.SC_Compose_Get_Recipes{});
}

pub fn CS_CHARGE_DEBT_STATE_REQ(session: *Session) !void {
    try session.send(.SC_CHARGE_DEBT_STATE_RSP, gen.SC_Charge_Debt_State_Rsp{});
}

pub fn CS_BIG_MONTH_CARD_DATA_REQ(session: *Session) !void {
    try session.send(.SC_BIG_MONTH_CARD_DATA_RSP, gen.SC_Big_Month_Card_Data_Rsp{
        .data = .{},
    });
}

pub fn CS_MONTHLY_CARD_REWARD_STATUS_REQ(session: *Session) !void {
    try session.send(.SC_MONTHLY_CARD_REWARD_STATUS_RSP, gen.SC_Monthly_Card_Reward_Status_RSP{});
}

pub fn CS_MONTH_CARD_QUERY(session: *Session) !void {
    try session.send(.SC_MONTH_CARD_QUERY, gen.SC_Month_Card_Query{});
}

pub fn CS_COLLECTION_GET_LIST(session: *Session) !void {
    try session.send(.SC_COLLECTION_GET_LIST, gen.SC_Collection_Get_List{});
}

pub fn CS_PATROL_MONSTER_REQ(session: *Session) !void {
    try session.send(.SC_PATROL_MONSTER_RES, gen.SC_Patrol_Monster_Res{});
}

pub fn CS_PATROL_MONSTER_POS_REQ(session: *Session) !void {
    try session.send(.SC_PATROL_MONSTER_POS_RES, gen.SC_Patrol_Monster_Pos_Res{});
}

pub fn CS_LOCK_PICKING_DATA_REQ(session: *Session) !void {
    try session.send(.SC_LOCK_PICKING_DATA_RSP, gen.SC_LockPicking_Data_Rsp{
        .info = .{ .pin_info = .{} },
    });
}

pub fn CS_ROOKIE_GUIDE_INFOS_REQ(session: *Session) !void {
    var guide_infos: [tables.platform_guides.items.len]gen.Rookie_Guide_Info = undefined;
    for (&guide_infos, tables.platform_guides.items) |*guide_info, *platform_guide| {
        guide_info.* = .{
            .guide_id = platform_guide.id,
            .is_guide_complete = true,
        };
    }

    try session.send(.SC_ROOKIE_GUIDE_INFOS_RES, gen.SC_Rookie_Guide_Infos_Res{
        .guide_infos = &guide_infos,
    });
}

pub fn CS_REQ_GUIDE_INFO(session: *Session) !void {
    try session.send(.SC_RES_GUIDE_INFO, gen.SC_Res_Guide_Info{});
}

pub fn CS_DUNGEONS_FULL_DATA(session: *Session) !void {
    try session.send(.SC_DUNGEONS_FULL_DATA, gen.SC_Dungeons_Full_Data{
        .data = .{
            .common_data = .{},
            .horde_data = .{},
            .wait_reward_data = .{},
            .group_state_data = .{},
            .select_reward_data = .{},
        },
    });
}

pub fn CS_DAILY_MISSION_QUERY(session: *Session) !void {
    try session.send(.SC_DAILY_MISSION_QUERY, gen.SC_Daily_Mission_Query{
        .data = .{
            .mission_list_data = .{},
            .reward_data = .{},
        },
    });
}

pub fn CS_BUFF_SYNC(session: *Session) !void {
    try session.send(.SC_BUFF_SYNC, gen.SC_Buff_Sync{});
}

pub fn CS_CASE_DATA(session: *Session) !void {
    try session.send(.SC_CASE_DATA, gen.SC_Case_Data{});
}

pub fn CS_FURNITURE_GET_INVENTORY_REQ(session: *Session) !void {
    try session.send(.SC_FURNITURE_GET_INVENTORY_RSP, gen.SC_Furniture_Get_Inventory_Rsp{});
}

pub fn CS_BLINDBOX_ACTIVITY_DATA_REQ(session: *Session) !void {
    try session.send(.SC_BLINDBOX_ACTIVITY_DATA_RSP, gen.SC_BlindboxActivity_Data_Rsp{
        .info = .{},
    });
}

pub fn CS_REQ_UNLOCKED_WIND_ROADS(session: *Session) !void {
    try session.send(.SC_RES_UNLOCKED_WIND_ROADS, gen.SC_Res_Unlocked_Wind_Roads{});
}

pub fn CS_DISABLE_FUNCTION_LIST(session: *Session) !void {
    try session.send(.SC_DISABLE_FUNCTION_LIST, gen.SC_DisableFunctionList{});
}

pub fn CS_BATTLE_PASS_DATA(session: *Session) !void {
    try session.send(.SC_BATTLE_PASS_DATA, gen.SC_Battle_Pass_Data{});
}

pub fn CS_REQ_REGION_PROGRESS(session: *Session) !void {
    try session.send(.SC_RES_REGION_PROGRESS, gen.SC_Res_Region_Progress{});
}

pub fn CS_INTERACTSTATE_ALL_DATA_REQ(session: *Session) !void {
    try session.send(.SC_INTERACTSTATE_ALL_DATA_RSP, gen.SC_InteractState_All_Data_RSP{});
}

pub fn CS_REQ_HORSE_TRACK_INFO(session: *Session) !void {
    try session.send(.SC_RES_HORSE_TRACK_INFO, gen.SC_Res_Horse_Track_Info{});
}

pub fn CS_COMPENDIUM_GET_DATA(session: *Session) !void {
    try session.send(.SC_COMPENDIUM_GET_DATA, gen.SC_Compendium_Get_Data{});
}

pub fn CS_LETTER_ALL_REQ(session: *Session) !void {
    try session.send(.SC_LETTER_ALL_RSP, gen.SC_Letter_All_Rsp{});
}

pub fn CS_HUNT_BOOK_QUERY_REQ(session: *Session) !void {
    try session.send(.SC_HUNT_BOOK_QUERY_RSP, gen.SC_Hunt_Book_Query_Rsp{
        .book = .{},
    });
}

pub fn CS_INTEL_RISK_VALUE_REQ(session: *Session) !void {
    try session.send(.SC_INTEL_RISK_VALUE_RSP, gen.SC_Intel_Risk_Value_Rsp{});
}

pub fn CS_FAVORITE_GAMEPLAY_FULL_REQ(session: *Session) !void {
    try session.send(.SC_FAVORITE_GAMEPLAY_FULL_RSP, gen.SC_Favorite_Gameplay_Full_Rsp{});
}

pub fn CS_INTEL_CENTER_INFO_REQ(session: *Session) !void {
    try session.send(.SC_INTEL_CENTER_INFO_RSP, gen.SC_Intel_Center_Info_Rsp{});
}

pub fn CS_PROFILE_FULL_DATA_REQ(session: *Session) !void {
    try session.send(.SC_PROFILE_FULL_DATA_RSP, gen.SC_Profile_Full_Data_Rsp{
        .profile_data = .{
            .uid = session.role_id,
            .name = "xeondev",
            .name_code = 0,
            .level = 1,
            .platform_data = .{},
        },
    });
}

pub fn CS_CHAT_GET_CONV_LIST(session: *Session) !void {
    try session.send(.SC_CHAT_GET_CONV_LIST, gen.SC_Chat_Get_Conv_List{});
}

pub fn CS_NEWSPAPER_ALL_REQ(session: *Session) !void {
    try session.send(.SC_NEWSPAPER_ALL_RSP, gen.SC_Newspaper_All_Rsp{});
}

pub fn CS_BIG_MONTH_CARD_PERIOD_REQ(session: *Session) !void {
    try session.send(.SC_BIG_MONTH_CARD_PERIOD_RSP, gen.SC_Big_Month_Card_Period_Rsp{
        .period = .{},
    });
}

pub fn CS_REQ_SET_SETTING(session: *Session) !void {
    try session.send(.SC_RES_SET_SETTING, gen.SC_Res_Set_Setting{});
}

pub fn CS_WANTED_TALENT_REQ(session: *Session) !void {
    try session.send(.SC_WANTED_TALENT_RSP, gen.SC_Wanted_Talent_Rsp{});
}

pub fn CS_ACTIVITY_LIST_REQ(session: *Session) !void {
    try session.send(.SC_ACTIVITY_LIST_RES, gen.SC_Activity_List_Res{
        .activity_list = .{},
    });
}

pub fn CS_REQ_AFFINITY_INFO(session: *Session) !void {
    try session.send(.SC_RES_AFFINITY_INFO, gen.SC_Res_Affinity_Info{});
}

pub fn CS_SHOP_GOODS(session: *Session) !void {
    try session.send(.SC_SHOP_GOODS, gen.SC_Shop_Goods{});
}

pub fn CS_URBAN_MEMORY_GET_DATA(session: *Session) !void {
    try session.send(.SC_URBAN_MEMORY_GET_DATA, gen.SC_Urban_Memory_Get_Data{});
}

pub fn CS_URBAN_MEMORY_GET_TRACK_REQ(session: *Session) !void {
    try session.send(.SC_URBAN_MEMORY_GET_TRACK_RSP, gen.SC_Urban_Memory_Get_Track_Rsp{});
}

pub fn CS_WANTED_GEMS_REQ(session: *Session) !void {
    try session.send(.SC_WANTED_GEMS_RSP, gen.SC_Wanted_Gems_Rsp{});
}

pub fn CS_CHARGE_GOODS_LIST(session: *Session) !void {
    try session.send(.SC_CHARGE_GOODS_LIST, gen.SC_Charge_Goods_List{});
}

pub fn CS_BATTLE_VERIFY_SWITCH_QUERY_REQ(session: *Session) !void {
    try session.send(.SC_BATTLE_VERIFY_SWITCH_QUERY_RSP, gen.SC_Battle_Verify_Switch_Query_Rsp{
        .report_enabled = false,
    });
}

pub fn CS_EXPOSE_GET_MONSTER_LIST(session: *Session) !void {
    try session.send(.SC_EXPOSE_GET_MONSTER_LIST, gen.SC_Expose_Get_Monster_List{});
}

pub fn CS_MAIL_GET_LIST(session: *Session) !void {
    try session.send(.SC_MAIL_GET_LIST, gen.SC_Mail_Get_List{});
}

pub fn CS_ACHIEVEMENT_QUERY(session: *Session) !void {
    try session.send(.SC_ACHIEVEMENT_QUERY, gen.SC_Achievement_Query{
        .data = .{},
    });
}

pub fn CS_NPC_POS_REQ(session: *Session) !void {
    try session.send(.SC_NPC_POS_RES, gen.SC_Npc_Pos_Res{});
}

pub fn CS_SIGN_GIFT_LIST_REQ(session: *Session) !void {
    try session.send(.SC_SIGN_GIFT_LIST_RSP, gen.SC_Sign_Gift_List_Rsp{});
}

pub fn CS_EXPOSE_GET_LINE_DATA(session: *Session) !void {
    try session.send(.SC_EXPOSE_GET_LINE_DATA, gen.SC_Expose_Get_Line_Data{});
}

pub fn CS_HOUSE_INFO_REQ(session: *Session) !void {
    try session.send(.SC_HOUSE_INFO_RSP, gen.SC_House_Info_Rsp{
        .house_sys_info = .{},
    });
}

pub fn CS_WANTED_GEM_CHAIN_REQ(session: *Session) !void {
    try session.send(.SC_WANTED_GEM_CHAIN_RSP, gen.SC_Wanted_Gem_Chain_Rsp{
        .gem_chain = .{},
    });
}

pub fn CS_ACCOUNT_INFO_QUERY_REQ(session: *Session) !void {
    try session.send(.SC_ACCOUNT_INFO_QUERY_RSP, gen.SC_Account_Info_Query_Rsp{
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
    });
}

pub fn CS_EXPOSE_GET_REGION_COUNT(session: *Session) !void {
    try session.send(.SC_EXPOSE_GET_REGION_COUNT, gen.SC_Expose_Get_Region_Count{});
}

pub fn CS_TEXT_MASK_QUERY_REQ(session: *Session) !void {
    try session.send(.SC_TEXT_MASK_QUERY_RSP, gen.SC_Text_Mask_Query_Rsp{});
}

pub fn CS_FRIEND_SETTING_LIST_REQ(session: *Session) !void {
    try session.send(.SC_FRIEND_SETTING_LIST_RSP, gen.SC_Friend_Setting_List_Rsp{});
}

pub fn CS_FRIEND_UPDATE_SETTING_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Friend_Update_Setting_Req.Decoded);

    try session.send(.SC_FRIEND_UPDATE_SETTING_RSP, gen.SC_Friend_Update_Setting_Rsp{
        .setting_data = .{
            .setting_type = request.setting_type,
            .value = request.value,
        },
    });
}

pub fn CS_FOLLOW_REWARD_REQ(session: *Session) !void {
    try session.send(.SC_FOLLOW_REWARD_RSP, gen.SC_Follow_Reward_Rsp{});
}

pub fn CS_WANTED_CREDIT_DATA(session: *Session) !void {
    try session.send(.SC_WANTED_CREDIT_DATA, gen.SC_SavePoint_Sync{});
}

pub fn CS_PROGRESS_EVENT_TRIGGER(session: *Session) !void {
    var request = try session.decodeBody(gen.CS_Progress_Event_Trigger.Decoded);

    var args_buffer: [128][]const u8 = undefined;
    const args = try request.args.toSlice(&args_buffer) orelse return session.send(
        .SC_PROGRESS_EVENT_TRIGGER,
        gen.SC_Progress_Event_Trigger{ .result = 1 },
    );

    try session.send(.SC_PROGRESS_EVENT_TRIGGER, gen.SC_Progress_Event_Trigger{
        .event = request.event,
        .args = args,
    });
}
