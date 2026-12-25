const std = @import("std");
const ArrayList = std.ArrayList;

const roze = @import("../roze.zig");
const tables = roze.tables;
const Session = roze.Session;
const gen = roze.protobuf.gen;
const pack = roze.protobuf.pack;
const Player = roze.Player;
const log = std.log.scoped(.@"roze-team");

const dummy_team_id: u32 = 1;
const dummy_team_name: []const u8 = "reversedrooms";

pub fn CS_CHARACTER_TEAMS(session: *Session) !void {
    var team_member_buffer: [4]gen.TeamMemberData = undefined;
    const team_members = pack.teamMembers(
        &team_member_buffer,
        &session.player.characterTeam().slots,
    );

    const team_data: gen.TeamData = .{
        .team_id = dummy_team_id,
        .name = dummy_team_name,
        .member_data = team_members,
    };

    var attrib_buffers: pack.AttribDataLists.Buffers(4) = undefined;
    const attrib_data = pack.teamMemberAttributes(
        &attrib_buffers,
        &session.player.characterTeam().slots,
    );

    try session.send(.SC_CHARACTER_TEAMS, gen.SC_Character_Teams{
        .teams = &.{team_data},
        .cur_team = .{
            .team_data = team_data,
            .attrib_data = attrib_data,
            .team_type = 0,
            .team_src = .{},
            .using_member_slot = 1,
        },
    });
    log.info("character teams rsp team_id={d} name={s} members={d} attrib_entries={d}", .{
        team_data.team_id,
        team_data.name,
        team_members.len,
        attrib_data.len,
    });
    for (team_members) |member| {
        log.info("  member slot={d} inst_id={d} character_id={d}", .{
            member.member_slot_id,
            member.inst_id,
            member.character_id,
        });
    }
}

pub fn CS_CHARACTER_UPDATE_TEAM(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Character_Update_Team.Decoded);
    var request_team = request.team_data orelse return session.send(
        .SC_CHARACTER_UPDATE_TEAM,
        gen.SC_Character_Update_Team{ .result = 1 },
    );

    var builder: Player.CharacterTeam.Builder = .init;
    while (try request_team.member_data.next()) |member| {
        if (session.player.getCharacterById(member.character_id) == null)
            return session.send(
                .SC_CHARACTER_UPDATE_TEAM,
                gen.SC_Character_Update_Team{ .result = 1 },
            );

        if (!builder.put(member.member_slot_id, member.character_id))
            return session.send(
                .SC_CHARACTER_UPDATE_TEAM,
                gen.SC_Character_Update_Team{ .result = 1 },
            );
    }

    switch (session.player.replaceCharacterTeam(builder)) {
        .success => {
            var attrib_buffers: pack.AttribDataLists.Buffers(4) = undefined;
            const attrib_data = pack.teamMemberAttributes(
                &attrib_buffers,
                &session.player.characterTeam().slots,
            );

            var team_member_buffer: [4]gen.TeamMemberData = undefined;
            const team_members = pack.teamMembers(
                &team_member_buffer,
                &session.player.characterTeam().slots,
            );

            return session.send(.SC_CHARACTER_UPDATE_TEAM, gen.SC_Character_Update_Team{
                .attrib_data = attrib_data,
                .team_data = .{
                    .team_id = dummy_team_id,
                    .name = dummy_team_name,
                    .member_data = team_members,
                },
            });
        },
        .team_is_empty => return session.send(
            .SC_CHARACTER_UPDATE_TEAM,
            gen.SC_Character_Update_Team{ .result = 1 },
        ),
    }
}
