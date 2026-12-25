const std = @import("std");

const roze = @import("../roze.zig");
const Player = roze.Player;
const Session = roze.Session;
const gen = roze.protobuf.gen;

pub fn CS_IDLE_STATE_REPORT_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_IdleState_Report_Req.Decoded);
    return session.send(.SC_IDLE_STATE_REPORT_RSP, gen.SC_IdleState_Report_Rsp{
        .is_idle = request.is_idle,
    });
}

pub fn CS_GAMETIME_ALIGN_REQ(session: *Session) !void {
    const current = session.player.currentTime();
    return session.send(.SC_GAMETIME_ALIGN_RSP, gen.SC_GameTime_Align_Rsp{
        .cur_time = current.minutes,
        .cur_weather = @backingInt(current.weather),
    });
}

pub fn CS_GAMETIME_SETUP_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_GameTime_Setup_Req.Decoded);
    const current = session.player.currentTime();
    const weather = Player.GameTime.Weather.fromInt(request.weather) orelse current.weather;

    session.player.updateTime(.{
        .minutes = request.slip_to_time,
        .weather = weather,
    });

    return session.send(.SC_GAMETIME_SETUP_RES, gen.SC_GameTime_Setup_Res{
        .slip_to_time = request.slip_to_time,
        .weather = request.weather,
    });
}

pub fn CS_SAVEPOINT_UNLOCK(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_SavePoint_Unlock.Decoded);
    try session.send(.SC_SAVEPOINT_UNLOCK, gen.SC_SavePoint_Unlock{
        .savepoint_id = request.savepoint_id,
    });
}

pub fn CS_SAVEPOINT_SYNC(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_SavePoint_Sync.Decoded);
    session.player.updateSavepoint(request.savepoint_id);
    try session.send(.SC_SAVEPOINT_SYNC, gen.SC_SavePoint_Sync{
        .savepoint_id = request.savepoint_id,
    });
}
