//! Debug-only instrumentation for the phase2 workaround build.
//!
//! roze-phase2 is a fork of roze (https://git.xeondev.com/roze/roze) and, as a
//! fork of roze, is by design required to be used together with bloom, the
//! client-side patch/proxy (https://git.xeondev.com/roze/bloom; not included).
//! 本项目是 roze 的 fork，按设计必须搭配 bloom 使用。
//!
//! Adds local wall-clock timestamps (UTC+8, matching the game logs) to every
//! std.log line and keeps a few lock-free counters so a periodic monitor can
//! prove that the server is alive while the client appears stuck at 65%.

const std = @import("std");
const Io = std.Io;
const log = std.log.scoped(.@"roze-diag");

const tz_offset_ms: i64 = 8 * std.time.ms_per_hour;

var rx_packets = std.atomic.Value(u64).init(0);
var rx_proto = std.atomic.Value(u64).init(0);
var rx_cmds = std.atomic.Value(u64).init(0);
var tx_packets = std.atomic.Value(u64).init(0);
var tx_proto = std.atomic.Value(u64).init(0);
var hb_rx = std.atomic.Value(u64).init(0);
var hb_tx = std.atomic.Value(u64).init(0);
var active_connections = std.atomic.Value(i64).init(0);

pub fn bumpRxPacket() void {
    _ = rx_packets.fetchAdd(1, .monotonic);
}
pub fn bumpRxProto() void {
    _ = rx_proto.fetchAdd(1, .monotonic);
}
pub fn bumpRxCmd() void {
    _ = rx_cmds.fetchAdd(1, .monotonic);
}
pub fn bumpTxPacket() void {
    _ = tx_packets.fetchAdd(1, .monotonic);
}
pub fn bumpTxProto() void {
    _ = tx_proto.fetchAdd(1, .monotonic);
}
pub fn bumpHbRx() void {
    _ = hb_rx.fetchAdd(1, .monotonic);
}
pub fn bumpHbTx() void {
    _ = hb_tx.fetchAdd(1, .monotonic);
}
pub fn connOpen() void {
    _ = active_connections.fetchAdd(1, .monotonic);
}
pub fn connClose() void {
    _ = active_connections.fetchSub(1, .monotonic);
}

pub fn monitor(io: Io) Io.Cancelable!void {
    while (true) {
        try io.sleep(Io.Duration.fromSeconds(5), .awake);
        log.info("alive rx_packets={d} rx_proto={d} rx_cmds={d} tx_packets={d} tx_proto={d} hb_rx={d} hb_tx={d} active_conns={d}", .{
            rx_packets.load(.monotonic),
            rx_proto.load(.monotonic),
            rx_cmds.load(.monotonic),
            tx_packets.load(.monotonic),
            tx_proto.load(.monotonic),
            hb_rx.load(.monotonic),
            hb_tx.load(.monotonic),
            active_connections.load(.monotonic),
        });
    }
}

/// Timestamped log function. Keeps the original level/scope/message shape so the
/// log stays grep-friendly, just prefixed with local time.
pub fn logFn(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    const io = std.Options.debug_io;
    const prev = io.swapCancelProtection(.blocked);
    defer _ = io.swapCancelProtection(prev);
    var buffer: [256]u8 = undefined;
    const stderr = std.debug.lockStderr(&buffer);
    defer std.debug.unlockStderr();
    const term = stderr.terminal();

    const ms = Io.Timestamp.now(io, .real).toMilliseconds();
    const local_ms = ms + tz_offset_ms;
    const secs: u64 = @intCast(@divFloor(local_ms, std.time.ms_per_s));
    const milli: u32 = @intCast(@mod(local_ms, std.time.ms_per_s));
    const epoch_seconds: std.time.epoch.EpochSeconds = .{ .secs = secs };
    const day_seconds = epoch_seconds.getDaySeconds();
    const hh = day_seconds.getHoursIntoDay();
    const mm = day_seconds.getMinutesIntoHour();
    const ss = day_seconds.getSecondsIntoMinute();

    term.writer.print("{d:0>2}:{d:0>2}:{d:0>2}.{d:0>3} {s}", .{
        hh,
        mm,
        ss,
        milli,
        level.asText(),
    }) catch {};
    if (scope != .default) term.writer.print("({t})", .{scope}) catch {};
    term.writer.print(": " ++ format ++ "\n", args) catch {};
    term.writer.flush() catch {};
}
