const std = @import("std");

pub const max_payload_size: usize = std.math.maxInt(u16) - 3;
pub const max_frame_size: usize = std.math.maxInt(u16);

pub const packet_connect_request: u8 = 1;
pub const packet_disconnect: u8 = 2;
pub const packet_set_user_slot: u8 = 3;
pub const packet_player_info: u8 = 4;
pub const packet_player_inventory_slot: u8 = 5;
pub const packet_request_world_data: u8 = 6;
pub const packet_world_info: u8 = 7;
pub const packet_request_essential_tiles: u8 = 8;
pub const packet_status: u8 = 9;
pub const packet_send_section: u8 = 10;
pub const packet_section_tile_frame: u8 = 11;
pub const packet_spawn_player: u8 = 12;
pub const packet_time: u8 = 18;
pub const packet_complete_connection_and_spawn: u8 = 49;
pub const packet_finished_connecting_to_server: u8 = 129;

pub fn packetName(id: u8) []const u8 {
    return switch (id) {
        1 => "ConnectRequest",
        2 => "Disconnect",
        3 => "SetUserSlot",
        4 => "PlayerInfo",
        5 => "PlayerInventorySlot",
        6 => "RequestWorldData",
        7 => "WorldInfo",
        8 => "RequestEssentialTiles",
        9 => "Status",
        10 => "SendSection",
        11 => "SectionTileFrame",
        12 => "SpawnPlayer",
        13 => "PlayerControls",
        14 => "PlayerActive",
        16 => "PlayerLife",
        17 => "TileManipulation",
        18 => "Time",
        20 => "TileSquare",
        21 => "ItemDrop",
        22 => "ItemOwner",
        23 => "NpcUpdate",
        27 => "ProjectileUpdate",
        28 => "NpcStrike",
        29 => "DestroyProjectile",
        32 => "ChestItem",
        35 => "PasswordRequired",
        36 => "PasswordSend",
        37 => "RemoveItemOwner",
        39 => "PlayerZone",
        40 => "PlayerMana",
        41 => "PlayerTeam",
        42 => "PlayerManaEffect",
        43 => "PlayerDamage",
        45 => "PlayerPvP",
        47 => "PlayerKillMe",
        49 => "CompleteConnectionAndSpawn",
        50 => "PlayerBuffs",
        51 => "NpcSpecial",
        54 => "SyncExtraValue",
        55 => "AddPlayerBuff",
        56 => "NpcName",
        57 => "UpdateGoodEvil",
        60 => "NpcHome",
        65 => "ChestName",
        68 => "ClientUUID",
        74 => "AnglerQuest",
        76 => "AnglerQuestFinished",
        78 => "InvasionProgress",
        82 => "NetModules",
        88 => "BossInvasionProgress",
        95 => "MoonLordCountdown",
        97 => "MinionTarget",
        98 => "PlayerLuck",
        101 => "GemLocks",
        103 => "MoonLordHorror",
        104 => "ShopOverride",
        109 => "BestiaryKillCount",
        110 => "BestiarySight",
        111 => "BestiaryChat",
        115 => "PlayerStealth",
        117 => "CreativePowers",
        118 => "CreativeUnlocks",
        119 => "CreativeResearch",
        129 => "FinishedConnectingToServer",
        136 => "CreativePowerPermissions",
        138 => "TeleportPylon",
        139 => "TeleportPylonHide",
        147 => "SyncLoadout",
        151 => "SyncCavernMonsterType",
        152 => "PlayerItemAnimation",
        154 => "PlayerUsedPotion",
        155 => "LoadNetModule",
        else => "Unknown",
    };
}

pub const Frame = struct {
    id: u8,
    payload: []u8,
};

pub const ByteReader = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) ByteReader {
        return .{ .data = data };
    }

    pub fn remaining(self: *const ByteReader) usize {
        return self.data.len - self.pos;
    }

    pub fn readByte(self: *ByteReader) !u8 {
        if (self.remaining() < 1) return error.EndOfPacket;
        const byte = self.data[self.pos];
        self.pos += 1;
        return byte;
    }

    pub fn readBytes(self: *ByteReader, len: usize) ![]const u8 {
        if (self.remaining() < len) return error.EndOfPacket;
        const bytes = self.data[self.pos..][0..len];
        self.pos += len;
        return bytes;
    }

    pub fn skip(self: *ByteReader, len: usize) !void {
        _ = try self.readBytes(len);
    }

    pub fn readU16Le(self: *ByteReader) !u16 {
        const bytes = try self.readBytes(2);
        return @as(u16, bytes[0]) |
            (@as(u16, bytes[1]) << 8);
    }

    pub fn readI16Le(self: *ByteReader) !i16 {
        const bits = try self.readU16Le();
        return @bitCast(bits);
    }

    pub fn readU32Le(self: *ByteReader) !u32 {
        const bytes = try self.readBytes(4);
        return @as(u32, bytes[0]) |
            (@as(u32, bytes[1]) << 8) |
            (@as(u32, bytes[2]) << 16) |
            (@as(u32, bytes[3]) << 24);
    }

    pub fn readI32Le(self: *ByteReader) !i32 {
        const bits = try self.readU32Le();
        return @bitCast(bits);
    }

    pub fn readF32Le(self: *ByteReader) !f32 {
        const bits = try self.readU32Le();
        return @bitCast(bits);
    }

    pub fn read7BitEncodedInt(self: *ByteReader) !usize {
        var result: usize = 0;
        var multiplier: usize = 1;

        for (0..5) |_| {
            const byte = try self.readByte();
            result += @as(usize, byte & 0x7f) * multiplier;
            if ((byte & 0x80) == 0) return result;
            multiplier *= 128;
        }

        return error.InvalidStringLength;
    }

    pub fn readString(self: *ByteReader) ![]const u8 {
        const len = try self.read7BitEncodedInt();
        return try self.readBytes(len);
    }
};

pub const ByteWriter = struct {
    buf: []u8,
    len: usize = 0,

    pub fn init(buf: []u8) ByteWriter {
        return .{ .buf = buf };
    }

    pub fn written(self: *const ByteWriter) []const u8 {
        return self.buf[0..self.len];
    }

    pub fn writeByte(self: *ByteWriter, byte: u8) !void {
        if (self.len >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.len] = byte;
        self.len += 1;
    }

    pub fn writeAll(self: *ByteWriter, bytes: []const u8) !void {
        if (self.buf.len - self.len < bytes.len) return error.BufferTooSmall;
        std.mem.copyForwards(u8, self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    pub fn writeU16Le(self: *ByteWriter, value: u16) !void {
        try self.writeByte(@truncate(value));
        try self.writeByte(@truncate(value >> 8));
    }

    pub fn writeI16Le(self: *ByteWriter, value: i16) !void {
        try self.writeU16Le(@bitCast(value));
    }

    pub fn writeU32Le(self: *ByteWriter, value: u32) !void {
        try self.writeByte(@truncate(value));
        try self.writeByte(@truncate(value >> 8));
        try self.writeByte(@truncate(value >> 16));
        try self.writeByte(@truncate(value >> 24));
    }

    pub fn writeI32Le(self: *ByteWriter, value: i32) !void {
        try self.writeU32Le(@bitCast(value));
    }

    pub fn writeU64Le(self: *ByteWriter, value: u64) !void {
        try self.writeByte(@truncate(value));
        try self.writeByte(@truncate(value >> 8));
        try self.writeByte(@truncate(value >> 16));
        try self.writeByte(@truncate(value >> 24));
        try self.writeByte(@truncate(value >> 32));
        try self.writeByte(@truncate(value >> 40));
        try self.writeByte(@truncate(value >> 48));
        try self.writeByte(@truncate(value >> 56));
    }

    pub fn writeF32Le(self: *ByteWriter, value: f32) !void {
        try self.writeU32Le(@bitCast(value));
    }

    pub fn write7BitEncodedInt(self: *ByteWriter, len: usize) !void {
        var value = len;
        while (value >= 0x80) {
            try self.writeByte(@intCast((value & 0x7f) | 0x80));
            value >>= 7;
        }
        try self.writeByte(@intCast(value));
    }

    pub fn writeString(self: *ByteWriter, value: []const u8) !void {
        try self.write7BitEncodedInt(value.len);
        try self.writeAll(value);
    }

    pub fn writeNetworkTextLiteral(self: *ByteWriter, value: []const u8) !void {
        try self.writeByte(0);
        try self.writeString(value);
    }
};

pub fn sendFrame(writer: anytype, packet_id: u8, payload: []const u8) !void {
    if (payload.len + 3 > std.math.maxInt(u16)) return error.PacketTooLarge;

    const packet_len: u16 = @intCast(payload.len + 3);
    var header: [3]u8 = undefined;
    header[0] = @truncate(packet_len);
    header[1] = @truncate(packet_len >> 8);
    header[2] = packet_id;

    try writer.writeAll(&header);
    try writer.writeAll(payload);
    try writer.flush();
}

pub fn readFrame(reader: anytype, payload_buf: []u8) !Frame {
    var header: [3]u8 = undefined;

    try reader.readSliceAll(header[0..]);

    const packet_len =
        @as(u16, header[0]) |
        (@as(u16, header[1]) << 8);

    if (packet_len < 3) {
        return error.InvalidPacketLength;
    }

    const packet_id = header[2];
    const payload_len: usize = @as(usize, packet_len) - 3;

    if (payload_len > payload_buf.len) {
        return error.PacketTooLarge;
    }

    const payload = payload_buf[0..payload_len];

    try reader.readSliceAll(payload);

    return .{
        .id = packet_id,
        .payload = payload,
    };
}

test "binary string roundtrip uses 7-bit length prefix" {
    var buf: [256]u8 = undefined;
    var writer = ByteWriter.init(buf[0..]);

    try writer.writeString("Terraria279");

    var reader = ByteReader.init(writer.written());
    try std.testing.expectEqualStrings("Terraria279", try reader.readString());
    try std.testing.expectEqual(@as(usize, 0), reader.remaining());
}
