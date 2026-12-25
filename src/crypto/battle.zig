const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;

const EncryptParams = struct {
    kind: u8,
    key: [16]u8 align(4),
};

pub const EncryptOptions = struct {
    role_id: u64,
    world_id: u64,
    attr_id: u64,
};

const Poison = enum(u8) {
    aes = 0,
    xxtea = 1,
    rc4 = 2,

    fn pick(seed: u64) Poison {
        return @fromBackingInt(@intCast(fmix64(seed ^ 0x3c79ac492ba7b653) % 3));
    }
};

pub const block_size_max: usize = 16;

pub fn encrypt(data: []align(16) u8, options: EncryptOptions) void {
    assert(data.len % block_size_max == 0);

    const h1 = fmix64(options.role_id +% 0x9e3779b97f4a7c15);
    const h2 = fmix64(h1 ^ (options.world_id +% 0xbf58476d1ce4e5b9));
    const seed = fmix64(h2 ^ (options.attr_id +% 0x94d049bb133111eb));
    var key: [16]u8 align(4) = undefined;
    mem.writeInt(u64, key[0..8], fmix64(seed ^ 0xa24baed4963ee407), .little);
    mem.writeInt(u64, key[8..16], fmix64(seed ^ 0x9fb21c651e98df25), .little);

    switch (Poison.pick(seed)) {
        .aes => aesEncrypt(data, &key),
        .xxtea => xxteaEncrypt(data, &key),
        .rc4 => rc4Stream(data, &key),
    }
}

fn fmix64(input: u64) u64 {
    var k = input;
    k ^= k >> 33;
    k *%= 0xff51afd7ed558ccd;
    k ^= k >> 33;
    k *%= 0xc4ceb9fe1a85ec53;
    k ^= k >> 33;
    return k;
}

fn rc4Stream(stream: []u8, key: *const [16]u8) void {
    var s: [256]u8 = undefined;
    for (&s, 0..) |*byte, idx| {
        byte.* = @intCast(idx);
    }

    var j: u8 = 0;
    for (0..256) |i| {
        j +%= key[i & 0x0f] +% s[i];
        mem.swap(u8, &s[i], &s[j]);
    }

    var i: u8 = 0;
    j = 0;
    for (stream) |*byte| {
        i +%= 1;
        j +%= s[i];
        mem.swap(u8, &s[i], &s[j]);
        const k = s[s[i] +% s[j]];
        byte.* ^= k;
    }
}

fn aesEncrypt(data: []u8, key: *const [16]u8) void {
    assert(data.len % 16 == 0);
    const ctx = std.crypto.core.aes.Aes128.initEnc(key.*);
    const blocks: [][16]u8 = @ptrCast(data);
    for (blocks) |*block| ctx.encrypt(block, block);
}

pub fn xxteaEncrypt(data: []align(16) u8, key: *align(4) const [16]u8) void {
    assert(data.len % 4 == 0);
    const data_ints: []u32 = @ptrCast(data);
    const key_ints: *const [4]u32 = @ptrCast(key);

    const n = data_ints.len;
    var rounds: usize = 6 + 52 / n;
    var sum: u32 = 0;
    var z: u32 = data_ints[n - 1];

    while (rounds > 0) : (rounds -= 1) {
        sum +%= 0x9e3779b9;
        const e: u32 = (sum >> 2) & 3;

        var p: usize = 0;
        while (p < n - 1) : (p += 1) {
            const y = data_ints[p + 1];
            data_ints[p] +%= mx(z, y, sum, key_ints, p, e);
            z = data_ints[p];
        }

        const y = data_ints[0];
        data_ints[n - 1] +%= mx(z, y, sum, key_ints, n - 1, e);
        z = data_ints[n - 1];
    }
}

fn mx(z: u32, y: u32, sum: u32, key: *const [4]u32, p: usize, e: u32) u32 {
    const term1 = ((z >> 5) ^ (y << 2)) +% ((y >> 3) ^ (z << 4));
    const term2 = (sum ^ y) +% (key[(p & 3) ^ e] ^ z);
    return term1 ^ term2;
}
