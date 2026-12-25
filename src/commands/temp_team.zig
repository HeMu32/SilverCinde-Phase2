//! Phase-2-only temporary-team handler for roze-phase2.
//! roze-phase2 is a fork of roze (https://git.xeondev.com/roze/roze) and, as a
//! fork of roze, is by design required to be used together with bloom, the
//! client-side patch/proxy (https://git.xeondev.com/roze/bloom; not included).
//! 本项目是 roze 的 fork，按设计必须搭配 bloom 使用。

const std = @import("std");

const roze = @import("../roze.zig");
const Session = roze.Session;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;
const log = std.log.scoped(.@"roze-temp-team");

/// PHASE2-ONLY WORKAROUND.
///
/// Step 11030003 of task 11030 runs the ChangeTmpTeam action. The map team
/// table maps that step to temporary team 1053:
///   p_mapteamtable:  ID 16, StepTmpTeam = ["11030003=1053", "11030011=1054"]
///   p_tmpteamtable:  ID 1053, TmpCharacters = [100160]
///   p_tmpcharactertable: 100160 -> CharacterID 1001
///
/// The client sends CS_SET_TMP_TEAM_REQ and waits for SC_SET_TMP_TEAM_RSP
/// before it lets the ChangeTmpTeam action finish. This handler serves that
/// single phase-2 temporary team. Team 1054 (step 11030011 / phase 3) is
/// intentionally not implemented in this phase2-only build.
const temp_team_id: u32 = 1053;
const temp_character_inst_id: u64 = 900000001;
const temp_character_id: u32 = 1001;

pub fn CS_SET_TMP_TEAM_REQ(session: *Session) !void {
    const request = session.decodeBody(gen.CS_Set_Tmp_Team_Req.Decoded) catch |err| {
        log.warn("CS_SET_TMP_TEAM_REQ decode failed: {t}", .{err});
        return;
    };

    const src = request.team_src orelse gen.TeamSrc.Decoded{};
    const map_team_type = @intFromEnum(gen.EnmTmpTeamType.ENM_TMP_TEAM_TYPE_MAP);
    log.info("set tmp team request team_type={d} src={d} src_ext={d} has_team_src={}", .{
        request.team_type,
        src.src,
        src.src_ext,
        request.team_src != null,
    });
    if (request.team_type != map_team_type or src.src_ext != 11030003) {
        log.warn("set tmp team request outside phase2 expectation (want type={d} src_ext=11030003); still serving team {d}", .{
            map_team_type,
            temp_team_id,
        });
    }

    // Build baseline attributes for the temporary character. The client's
    // CharacterTempData creates a Trial character for inst_id 900000001 from
    // TmpCharacter 100160 (CharacterID 1001); the team member and attrib_data
    // must refer to that same temporary inst_id, not to the permanent 1001.
    var elem_buffer: pack.AttribDataElemBuffer = undefined;
    const temp_char: Player.Character = .{
        .id = temp_character_id,
        .level = Player.Character.default_level,
        .break_level = Player.Character.default_break_level,
    };
    const attrs = pack.attributeData(&temp_char, &elem_buffer);
    log.info("temp character baseline id={d} level={d} break_level={d} attr_count={d}", .{
        temp_character_id,
        temp_char.level,
        temp_char.break_level,
        attrs.len,
    });

    const attrib_list = [_]gen.PBCharacterAttribData{.{
        .inst_id = temp_character_inst_id,
        .attrib_data = attrs,
    }};
    const member_list = [_]gen.TeamMemberData{.{
        .member_slot_id = 1,
        .inst_id = temp_character_inst_id,
        .character_id = temp_character_id,
    }};
    const team_data: gen.TeamData = .{
        .team_id = temp_team_id,
        .name = "temp_team",
        .member_data = &member_list,
    };

    try session.send(.SC_SET_TMP_TEAM_RSP, gen.SC_Set_Tmp_Team_Rsp{
        .result = 0,
        .team_type = request.team_type,
        .team_src = .{ .src = src.src, .src_ext = src.src_ext },
        .cur_team = .{
            .team_type = map_team_type,
            .team_src = .{ .src = src.src, .src_ext = src.src_ext },
            .using_member_slot = 1,
            .team_data = team_data,
            .attrib_data = &attrib_list,
            .temporary_liquid = null,
            .character_temporary_liquid = &.{},
        },
    });
    log.info("set tmp team rsp result=0 team_id={d} slot=1 inst_id={d} character_id={d} attrs={d}", .{
        temp_team_id,
        temp_character_inst_id,
        temp_character_id,
        attrs.len,
    });
    log.info("SC_SET_TMP_TEAM_RSP cur_team type={d} team_id={d} member_slots={d} attrib_inst={d} attrib_entries={d} src={d} src_ext={d}", .{
        map_team_type,
        temp_team_id,
        member_list.len,
        temp_character_inst_id,
        attrib_list[0].attrib_data.len,
        src.src,
        src.src_ext,
    });
}
