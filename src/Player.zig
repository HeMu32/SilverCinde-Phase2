storage: *Storage,
storage_needs_save: bool,

const Player = @This();

const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;

const roze = @import("roze.zig");
const tables = roze.tables;

pub const Storage = @import("Player/Storage.zig");

pub const default_map_id: u64 = 901001001001;
pub const default_savepoint_id: u64 = 12020019;
pub const default_world_level: u32 = 7;
pub const default_team_level: u32 = 80;

pub fn characterTeam(player: *const Player) CharacterTeam {
    const team_storage = &player.storage.aggregate.character_team;
    var result: CharacterTeam = .empty;
    for (&result.slots, team_storage.slots) |*view_slot, storage_slot| {
        if (storage_slot.characterId()) |id| {
            view_slot.* = player.getCharacterById(id).?;
        }
    }
    return result;
}

pub const CharacterTeam = struct {
    slots: [slot_count]?Character,

    pub const slot_count = 4;

    pub const empty: CharacterTeam = .{ .slots = @splat(null) };

    pub fn isEmpty(team: CharacterTeam) bool {
        for (team.slots) |char_maybe| {
            if (char_maybe != null) return false;
        }

        return true;
    }

    pub const Builder = struct {
        char_ids: [slot_count]?u32,

        pub const init: CharacterTeam.Builder = .{ .char_ids = @splat(null) };

        pub fn put(team_builder: *CharacterTeam.Builder, slot: u32, id: u32) bool {
            if (std.math.clamp(slot, 1, 4) != slot) return false;
            const index = slot - 1;
            if (team_builder.char_ids[index] != null) return false;
            for (team_builder.char_ids) |existing_id| {
                if (existing_id == id) return false;
            }

            team_builder.char_ids[index] = id;
            return true;
        }

        pub fn isEmpty(team_builder: *const CharacterTeam.Builder) bool {
            for (team_builder.char_ids) |char_id_maybe| {
                if (char_id_maybe != null) return false;
            }

            return true;
        }
    };
};

pub const GameTime = struct {
    minutes: u32,
    weather: Weather,

    pub const minutes_in_day = 24 * 60;

    pub const Weather = enum(u32) {
        sunny = 1,
        rainy = 2,
        after_rain = 3,
        foggy = 4,

        pub fn fromInt(int: u32) ?Weather {
            return std.enums.fromInt(Weather, int);
        }
    };
};

pub const Character = struct {
    id: u32,
    level: u32,
    break_level: u32,

    pub const count_max = tables.characters.items.len;
    pub const default_level: u32 = 80;
    pub const default_break_level: u32 = 6;

    // TODO: in the Storage layer, there's currently no Character representation,
    // because there's simply nothing to store.
    // All characters are unlocked and are of the same level.

    pub const Iterator = struct {
        character_table_index: u64,

        pub fn next(it: *Iterator) ?Character {
            if (it.character_table_index >= tables.characters.items.len) return null;
            defer it.character_table_index += 1;
            return .{
                .id = tables.characters.items[it.character_table_index].id,
                .level = default_level,
                .break_level = default_break_level,
            };
        }
    };
};

pub fn characters(player: *const Player) Character.Iterator {
    _ = player;
    return .{ .character_table_index = 0 };
}

pub fn getCharacterById(player: *const Player, char_id_u64: u64) ?Character {
    _ = player;
    const char_id: u32 = std.math.cast(u32, char_id_u64) orelse return null;
    if (tables.characters.get(char_id) == null) return null;
    return .{
        .id = char_id,
        .level = Character.default_level,
        .break_level = Character.default_break_level,
    };
}

pub fn currentTime(player: *const Player) GameTime {
    return .{
        .minutes = player.storage.aggregate.game_time.minutes,
        .weather = Storage.GameTime.WeatherIndexer.keyForIndex(
            player.storage.aggregate.game_time.weather_index,
        ),
    };
}

pub fn updateTime(player: *Player, new_time: GameTime) void {
    player.storage_needs_save = true;
    player.storage.aggregate.game_time = .{
        .minutes = @intCast(new_time.minutes % GameTime.minutes_in_day),
        .weather_index = @intCast(Storage.GameTime.WeatherIndexer.indexOf(new_time.weather)),
    };
}

pub fn getUnlockedSavepoints(player: *const Player) []const u64 {
    return (&player.storage.aggregate.savepoint.id)[0..1]; // TODO
}

pub fn getCurrentSavepoint(player: *const Player) u64 {
    return player.storage.aggregate.savepoint.id;
}

pub fn updateSavepoint(player: *Player, id: u64) void {
    player.storage_needs_save = true;
    player.storage.aggregate.savepoint.id = id;
}

pub const ReplaceCharacterTeamResult = enum {
    success,
    team_is_empty,
};

pub fn replaceCharacterTeam(
    player: *Player,
    team_builder: CharacterTeam.Builder,
) ReplaceCharacterTeamResult {
    if (team_builder.isEmpty()) return .team_is_empty;
    player.storage_needs_save = true;

    for (
        &player.storage.aggregate.character_team.slots,
        team_builder.char_ids,
    ) |*slot, char_id_maybe| {
        slot.* = if (char_id_maybe) |id| .fromCharacterId(id) else .none;
    }
    return .success;
}

pub fn init(options: struct {
    storage: *Storage,
}) Player {
    return .{
        .storage = options.storage,
        .storage_needs_save = false,
    };
}

pub fn fillStorageWithDefaults(storage: *Storage) void {
    storage.* = .init;
    var player: Player = .init(.{ .storage = storage });
    assert(player.replaceCharacterTeam(.{
        .char_ids = .{ 1504, 1008, 1502, null },
    }) == .success);
}
