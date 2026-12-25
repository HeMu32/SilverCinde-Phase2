//! In-memory state for the Act V main quest "炉芯、她心" (task 11030).
//!
//! roze-phase2 is a fork of roze (https://git.xeondev.com/roze/roze) and, as a
//! fork of roze, is by design required to be used together with bloom, the
//! client-side patch/proxy (https://git.xeondev.com/roze/bloom; not included).
//! 本项目是 roze 的 fork，按设计必须搭配 bloom 使用。
//!
//! `commands.zig` registers every public declaration of a command namespace as a
//! packet handler, so the quest snapshot helpers live in this separate file and
//! are shared between `commands/task.zig` and `commands/login.zig`.

const std = @import("std");

const roze = @import("roze.zig");
const gen = roze.protobuf.gen;
const log = std.log.scoped(.@"roze-task");

pub const task_id: u32 = 11030;
pub const task_type: u32 = 1;

pub const first_step_id: u64 = 11030001;
pub const boss_step2_step_id: u64 = 11030003;
pub const boss_step3_step_id: u64 = 11030011;
pub const server_action_1: u64 = 1103000801;
pub const server_action_2: u64 = 1103000802;

const default_step_actions = [_]gen.TaskAction{
    .{ .action_id = 1103000100, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103000101, .progress = 0, .max_progress = 1 },
};

const step2_actions = [_]gen.TaskAction{
    .{ .action_id = 1103000300, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103000301, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103000302, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103000303, .progress = 0, .max_progress = 1 },
};

const step3_actions = [_]gen.TaskAction{
    .{ .action_id = 1103001100, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103001101, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103001102, .progress = 0, .max_progress = 1 },
    .{ .action_id = 1103001103, .progress = 0, .max_progress = 1 },
};

/// Per-process quest progress (debug only, not persisted).
///
/// PHASE2-ONLY WORKAROUND: seed the Act V quest directly at step 11030003 so
/// the client enters the second Ashley boss battlefield (107) without replaying
/// phase 1 (106). This copy is intentionally independent from roze-upstream.
pub var current_step_id: u64 = boss_step2_step_id;

fn currentStepActions() []const gen.TaskAction {
    return switch (current_step_id) {
        boss_step2_step_id => &step2_actions,
        boss_step3_step_id => &step3_actions,
        else => &default_step_actions,
    };
}

pub fn currentTaskData() gen.TaskData {
    return .{
        .task_id = task_id,
        .task_type = task_type,
        .current_step = .{
            .step_id = current_step_id,
            .actions = currentStepActions(),
        },
        .is_activated = true,
        .local_variables = &.{},
    };
}

/// Builds the initial PlayerTaskData into caller-provided storage (the response
/// is encoded synchronously before the buffer goes out of scope).
pub fn playerTaskData(buffer: *[1]gen.TaskData) gen.PlayerTaskData {
    buffer[0] = currentTaskData();
    return .{
        .processing_tasks = buffer[0..],
        .finished_tasks = &.{},
    };
}

pub fn advanceStepOnAction(action_id: u64) void {
    switch (action_id) {
        server_action_1, server_action_2 => {
            if (current_step_id != 11030008) {
                log.info("quest step advanced to 11030008 on server action {d}", .{action_id});
                current_step_id = 11030008;
            }
        },
        else => {},
    }
}

/// Debug-only: log a task snapshot with its step and every action.
pub fn logTaskData(prefix: []const u8, task: gen.TaskData) void {
    const step_id: u64 = if (task.current_step) |step| step.step_id else 0;
    const action_count: usize = if (task.current_step) |step| step.actions.len else 0;
    log.info("{s}: task_id={d} task_type={d} step_id={d} activated={} action_count={d}", .{
        prefix,
        task.task_id,
        task.task_type,
        step_id,
        task.is_activated,
        action_count,
    });
    if (task.current_step) |step| {
        for (step.actions) |action| {
            log.info("{s}:   action_id={d} progress={d}/{d}", .{
                prefix,
                action.action_id,
                action.progress,
                action.max_progress,
            });
        }
    }
}

pub fn logPlayerTaskData(prefix: []const u8, data: gen.PlayerTaskData) void {
    log.info("{s}: processing={d} finished={d}", .{
        prefix,
        data.processing_tasks.len,
        data.finished_tasks.len,
    });
    for (data.processing_tasks) |task| logTaskData(prefix, task);
    for (data.finished_tasks) |task| logTaskData(prefix, task);
}
