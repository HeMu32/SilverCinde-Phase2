const std = @import("std");

const roze = @import("../roze.zig");
const Player = roze.Player;
const Session = roze.Session;
const gen = roze.protobuf.gen;
const task_state = @import("../task_state.zig");
const log = std.log.scoped(.@"roze-task");

pub fn CS_REQ_TASK_LIST(session: *Session) !void {
    log.info("task list request -> seed task {d}/{d} step {d}", .{
        task_state.task_id,
        task_state.task_type,
        task_state.current_step_id,
    });
    var buffer: [1]gen.TaskData = undefined;
    const task_data = task_state.playerTaskData(&buffer);
    task_state.logPlayerTaskData("SC_RES_TASK_LIST.task_data", task_data);
    try session.send(.SC_RES_TASK_LIST, gen.SC_Task_List{
        .result = 0,
        .task_data = task_data,
    });
}

pub fn CS_TASK_ACTION_UPDATE(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_ActionUpdate.Decoded);
    log.info("action update action_id={d} task_type={d} progress={d} server_step={d}", .{
        request.action_id,
        request.task_type,
        request.progress,
        task_state.current_step_id,
    });
    log.info("action update current snapshot step={d}", .{task_state.current_step_id});
    task_state.advanceStepOnAction(request.action_id);
    const progress: u32 = if (request.progress > 0) request.progress else 1;
    log.info("SC_TASK_ACTION_UPDATE -> result=0 action_id={d} task_type={d} progress={d}/{d} server_step={d}", .{
        request.action_id,
        request.task_type,
        progress,
        1,
        task_state.current_step_id,
    });
    try session.send(.SC_TASK_ACTION_UPDATE, gen.SC_Task_ActionUpdate{
        .result = 0,
        .action_id = request.action_id,
        .task_type = request.task_type,
        .progress = progress,
        .max_progress = 1,
    });
}

pub fn CS_TASK_ACTIVATE_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Activate_Req.Decoded);
    log.info("activate task_id={d} task_type={d}", .{ request.task_id, request.task_type });
    if (request.task_id == task_state.task_id and request.task_type == task_state.task_type) {
        log.info("activate request matches seeded task; keeping server step={d}", .{task_state.current_step_id});
    } else {
        log.warn("activate request for unexpected task_id={d} task_type={d}", .{ request.task_id, request.task_type });
    }
    try session.send(.SC_TASK_ACTIVATE_RSP, gen.SC_Task_Activate_Rsp{
        .result = 0,
        .task_id = request.task_id,
        .task_type = request.task_type,
    });
}

pub fn CS_TASK_RESET_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Reset_Req.Decoded);
    var results_buffer: [16]gen.TaskResetResult = undefined;
    var results: std.ArrayList(gen.TaskResetResult) = .initBuffer(&results_buffer);
    var tasks = request.tasks;
    while (try tasks.next()) |task| {
        log.info("reset task_id={d} task_type={d}", .{ task.task_id, task.task_type });
        results.appendAssumeCapacity(.{
            .result = 0,
            .task = .{ .task_id = task.task_id, .task_type = task.task_type },
        });
    }
    // PHASE2-ONLY WORKAROUND: keep resets on the phase-2 step (11030003).
    task_state.current_step_id = task_state.boss_step2_step_id;
    log.info("reset rsp result=0 entries={d} server_step={d}", .{ results.items.len, task_state.current_step_id });
    try session.send(.SC_TASK_RESET_RSP, gen.SC_Task_Reset_Rsp{
        .result = 0,
        .results = results.items,
    });
}

pub fn CS_TASK_TRACK_DATA_REQ(session: *Session) !void {
    const tracked = [_]gen.TaskTrackData{.{
        .world_map_id = Player.default_map_id,
        .task = .{ .task_id = task_state.task_id, .task_type = task_state.task_type },
    }};
    try session.send(.SC_TASK_TRACK_DATA_RSP, gen.SC_Task_Track_Data_Rsp{
        .tracked = &tracked,
    });
}

pub fn CS_TASK_TRACK_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Track_Req.Decoded);
    log.info("track request world_map_id={d}", .{request.world_map_id});
    const task: ?gen.TaskIdType = if (request.task) |t|
        .{ .task_id = t.task_id, .task_type = t.task_type }
    else
        null;
    try session.send(.SC_TASK_TRACK_RSP, gen.SC_Task_Track_Rsp{
        .result = 0,
        .task = task,
        .world_map_id = request.world_map_id,
    });
}

pub fn CS_TASK_CANCEL_TRACK_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Cancel_Track_Req.Decoded);
    log.info("cancel track request world_map_id={d}", .{request.world_map_id});
    const task: ?gen.TaskIdType = if (request.task) |t|
        .{ .task_id = t.task_id, .task_type = t.task_type }
    else
        null;
    try session.send(.SC_TASK_CANCEL_TRACK_RSP, gen.SC_Task_Cancel_Track_Rsp{
        .result = 0,
        .task = task,
        .world_map_id = request.world_map_id,
    });
}

pub fn CS_TASK_GET_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Get_Req.Decoded);
    log.info("task get request bytes={d}", .{request.task.data.len});
    task_state.logTaskData("SC_TASK_GET_RSP.task", task_state.currentTaskData());
    const tasks = [_]gen.TaskOneData{.{
        .result = 0,
        .task = task_state.currentTaskData(),
        .finished = false,
    }};
    try session.send(.SC_TASK_GET_RSP, gen.SC_Task_Get_Rsp{
        .result = 0,
        .tasks = &tasks,
    });
}

pub fn CS_TASK_ACCEPT_REQ(session: *Session) !void {
    const request = try session.decodeBody(gen.CS_Task_Accept_Req.Decoded);
    log.info("accept task_id={d} task_type={d}", .{ request.task_id, request.task_type });
    try session.send(.SC_TASK_ACCEPT_RSP, gen.SC_Task_Accept_Rsp{
        .result = 0,
        .task_id = request.task_id,
        .task_type = request.task_type,
    });
}

pub fn CS_TASK_ACCEPT_INFO_REQ(session: *Session) !void {
    try session.send(.SC_TASK_ACCEPT_INFO_RSP, gen.SC_Task_Accept_Info_Rsp{
        .result = 0,
        .task_accept_infos = &.{},
    });
}
