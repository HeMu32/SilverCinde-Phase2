const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;
const P256 = std.crypto.ecc.P256;
const Sha256 = std.crypto.hash.sha2.Sha256;
const Aes256Gcm = std.crypto.aead.aes_gcm.Aes256Gcm;

pub const battle = @import("crypto/battle.zig");

const der_prefix: []const u8 = &.{
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86,
    0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a,
    0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
    0x42, 0x00,
};

const server_private_key: [32]u8 = .{
    0xfe, 0xb3, 0x76, 0xd6, 0x97, 0x21, 0xed, 0x4f,
    0x3a, 0xb4, 0x05, 0x3b, 0xac, 0xab, 0x49, 0x60,
    0x90, 0x3c, 0x4c, 0x67, 0x32, 0xea, 0x11, 0x59,
    0x7e, 0xf8, 0x57, 0x92, 0x1a, 0x24, 0xf8, 0x99,
};

pub const DecryptOptions = struct {
    key: DerivedKey,
    output_buffer: []u8,
    input: []const u8,
    associated: []const u8,
};

pub const p256_der_size = 91;
pub const overhead = 28;

pub const DecryptError = error{
    NoSpaceLeft,
    BadPayload,
};

pub const DeriveKeyError = error{BadClientPublicKey};

pub const DerivedKey = struct {
    bytes: [32]u8,

    pub const Error = error{BadClientPublicKey};

    pub fn derive(client_public_key_der: *const [p256_der_size]u8) Error!DerivedKey {
        if (!mem.startsWith(u8, client_public_key_der, der_prefix))
            return error.BadClientPublicKey;

        const client_public_key_sec1 = client_public_key_der[der_prefix.len..p256_der_size];
        const client_public_key = P256.fromSec1(client_public_key_sec1) catch return error.BadClientPublicKey;

        const shared_point = client_public_key.mul(server_private_key, .big) catch
            return error.BadClientPublicKey;
        const shared_key = shared_point.affineCoordinates().x.toBytes(.big);

        var bytes: [32]u8 = undefined;
        Sha256.hash(&shared_key, &bytes, .{});
        return .{ .bytes = bytes };
    }
};

pub fn decrypt(options: DecryptOptions) DecryptError![]u8 {
    if (options.input.len < overhead) return error.BadPayload;
    if (options.output_buffer.len < options.input.len - overhead) return error.NoSpaceLeft;

    const iv = options.input[0..12];
    const ciphertext = options.input[12..][0 .. options.input.len - 28];
    const tag = options.input[options.input.len - 16 ..][0..16];

    const result = options.output_buffer[0..ciphertext.len];
    Aes256Gcm.decrypt(
        result,
        ciphertext,
        tag.*,
        options.associated,
        iv.*,
        options.key.bytes,
    ) catch |err| switch (err) {
        error.AuthenticationFailed => return error.BadPayload,
    };
    return result;
}

pub fn decryptSentinel(comptime sentinel: u8, options: DecryptOptions) DecryptError![:sentinel]u8 {
    if (options.output_buffer.len < (options.input.len + 1) - overhead) return error.NoSpaceLeft;
    const result = try decrypt(options);
    options.output_buffer[result.len] = sentinel;
    return options.output_buffer[0..result.len :sentinel];
}

pub const EncryptOptions = struct {
    key: DerivedKey,
    iv: [12]u8,
    plaintext: []const u8,
    /// Must be plaintext.len + overhead.
    ciphertext: []u8,
    associated: []const u8,
};

pub fn encrypt(options: EncryptOptions) void {
    assert(options.ciphertext.len == options.plaintext.len + overhead);
    const ct = options.ciphertext;
    @memcpy(ct[0..12], &options.iv);

    const tag = ct[ct.len - 16 ..][0..16];
    const ciphertext = ct[12..][0 .. ct.len - 28];
    Aes256Gcm.encrypt(
        ciphertext,
        tag,
        options.plaintext,
        options.associated,
        options.iv,
        options.key.bytes,
    );
}
