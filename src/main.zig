const std = @import("std");
const net = std.Io.net;
const protocol = @import("protocol.zig");

const port: u16 = 7777;
const max_out_payload_size: usize = 65532;

const player_id: u8 = 0;

const world_name = "Zigaria";
const world_width: i16 = 200;
const world_height: i16 = 150;
const spawn_x: i16 = world_width / 2;
const spawn_y: i16 = world_height / 2;
const world_surface: i16 = 60;
const rock_layer: i16 = 100;

const ByteReader = protocol.ByteReader;
const ByteWriter = protocol.ByteWriter;
const readFrame = protocol.readFrame;
const sendFrame = protocol.sendFrame;

const packet_connect_request = protocol.packet_connect_request;
const packet_set_user_slot = protocol.packet_set_user_slot;
const packet_player_info = protocol.packet_player_info;
const packet_player_inventory_slot = protocol.packet_player_inventory_slot;
const packet_request_world_data = protocol.packet_request_world_data;
const packet_world_info = protocol.packet_world_info;
const packet_request_essential_tiles = protocol.packet_request_essential_tiles;
const packet_status = protocol.packet_status;
const packet_send_section = protocol.packet_send_section;
const packet_section_tile_frame = protocol.packet_section_tile_frame;
const packet_spawn_player = protocol.packet_spawn_player;

const PlayerInfo = struct {
    id: u8,
    name: []const u8,
    difficulty_flags: u8,
};

const InventorySlot = struct {
    player_id: u8,
    slot: u16,
    stack: i16,
    prefix: u8,
    item_net_id: i16,
};

const EssentialTilesRequest = struct {
    x: i32,
    y: i32,
};

const SpawnRequest = struct {
    player_id: u8,
    x: i16,
    y: i16,
    respawn_time: i32,
    context: u8,
};

const PlayerSession = struct {
    id: u8 = player_id,
    got_player_info: bool = false,
    got_world_data_request: bool = false,
    got_essential_tiles_request: bool = false,
    inventory_packets: usize = 0,
    name_buf: [64]u8 = undefined,
    name_len: usize = 0,

    fn setName(self: *PlayerSession, new_name: []const u8) void {
        self.name_len = @min(new_name.len, self.name_buf.len);
        std.mem.copyForwards(u8, self.name_buf[0..self.name_len], new_name[0..self.name_len]);
    }

    fn name(self: *const PlayerSession) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;

    const addr = try net.IpAddress.parseIp4("0.0.0.0", port);

    var server = try addr.listen(io, .{
        .mode = .stream,
        .protocol = .tcp,
    });
    defer server.deinit(io);

    std.debug.print("listening on 0.0.0.0:{d}\n", .{port});

    while (true) {
        var conn = try server.accept(io);
        defer conn.close(io);

        std.debug.print("client connected\n", .{});

        handleClient(io, &conn) catch |err| {
            std.debug.print("client error: {}\n", .{err});
        };

        std.debug.print("client disconnected\n", .{});
    }
}

fn handleClient(io: std.Io, conn: anytype) !void {
    var read_buf: [4096]u8 = undefined;
    var reader_state = conn.reader(io, &read_buf);
    const reader = &reader_state.interface;

    var write_buf: [4096]u8 = undefined;
    var writer_state = conn.writer(io, &write_buf);
    const writer = &writer_state.interface;

    var payload_buf: [protocol.max_payload_size]u8 = undefined;
    var session: PlayerSession = .{};

    while (true) {
        const frame = readFrame(reader, payload_buf[0..]) catch |err| switch (err) {
            error.EndOfStream => return,
            else => return err,
        };

        std.debug.print("packet_id = {d}, payload_len = {d}\n", .{ frame.id, frame.payload.len });

        switch (frame.id) {
            packet_connect_request => try handleConnectRequest(writer, &session, frame.payload),
            packet_player_info => try handlePlayerInfo(&session, frame.payload),
            packet_player_inventory_slot => handleInventorySlot(&session, frame.payload) catch |err| {
                std.debug.print("bad inventory slot packet: {}\n", .{err});
            },
            packet_request_world_data => try handleRequestWorldData(writer, &session, frame.payload),
            packet_request_essential_tiles => try handleRequestEssentialTiles(writer, &session, frame.payload),
            packet_spawn_player => handleSpawnPlayer(&session, frame.payload) catch |err| {
                std.debug.print("bad spawn packet: {}\n", .{err});
            },
            else => std.debug.print("unhandled packet: {d}\n", .{frame.id}),
        }
    }
}

fn handleConnectRequest(writer: anytype, session: *PlayerSession, payload: []const u8) !void {
    var reader = ByteReader.init(payload);
    const version = try reader.readString();

    std.debug.print("client version: {s}\n", .{version});

    session.id = player_id;
    try sendSetUserSlot(writer, session.id);
}

fn handlePlayerInfo(session: *PlayerSession, payload: []const u8) !void {
    const info = parsePlayerInfo(payload) catch |err| {
        std.debug.print("failed to parse player info: {}\n", .{err});
        return err;
    };

    session.setName(info.name);
    session.got_player_info = true;

    std.debug.print(
        "player info: id={d}, name={s}, difficulty_flags=0x{x}\n",
        .{ info.id, session.name(), info.difficulty_flags },
    );
}

fn handleInventorySlot(session: *PlayerSession, payload: []const u8) !void {
    const slot = try parseInventorySlot(payload);
    session.inventory_packets += 1;

    if (session.inventory_packets <= 5 or session.inventory_packets % 100 == 0) {
        std.debug.print(
            "inventory slot #{d}: player={d}, slot={d}, stack={d}, prefix={d}, item={d}\n",
            .{
                session.inventory_packets,
                slot.player_id,
                slot.slot,
                slot.stack,
                slot.prefix,
                slot.item_net_id,
            },
        );
    }
}

fn handleRequestWorldData(writer: anytype, session: *PlayerSession, payload: []const u8) !void {
    if (payload.len != 0) {
        std.debug.print("request world data has unexpected payload_len={d}\n", .{payload.len});
    }

    session.got_world_data_request = true;
    std.debug.print("sending world info\n", .{});
    try sendWorldInfo(writer);
}

fn handleRequestEssentialTiles(writer: anytype, session: *PlayerSession, payload: []const u8) !void {
    const request = try parseEssentialTilesRequest(payload);

    session.got_essential_tiles_request = true;
    std.debug.print("essential tiles requested around x={d}, y={d}\n", .{ request.x, request.y });

    try sendStatus(writer, 1, "Sending minimal world section");
    try sendSection(writer);
    try sendSectionTileFrame(writer);
}

fn handleSpawnPlayer(session: *PlayerSession, payload: []const u8) !void {
    const request = try parseSpawnRequest(payload);
    std.debug.print(
        "spawn requested: player={d}, x={d}, y={d}, respawn_time={d}, context={d}, known_name={s}\n",
        .{ request.player_id, request.x, request.y, request.respawn_time, request.context, session.name() },
    );
}

fn parsePlayerInfo(payload: []const u8) !PlayerInfo {
    return parseCurrentPlayerInfo(payload) catch parseLegacyPlayerInfo(payload);
}

fn parseCurrentPlayerInfo(payload: []const u8) !PlayerInfo {
    var reader = ByteReader.init(payload);

    const id = try reader.readByte();
    _ = try reader.readByte(); // skin variant
    _ = try reader.readByte(); // voice variant
    _ = try reader.readF32Le(); // voice pitch offset
    _ = try reader.readByte(); // hair
    const name = try reader.readString();
    _ = try reader.readByte(); // hair dye
    _ = try reader.readU16Le(); // hide visual flags
    _ = try reader.readByte(); // hide misc
    try reader.skip(7 * 3); // hair, skin, eye, shirt, undershirt, pants, shoe colors
    const difficulty_flags = try reader.readByte();

    return .{
        .id = id,
        .name = name,
        .difficulty_flags = difficulty_flags,
    };
}

fn parseLegacyPlayerInfo(payload: []const u8) !PlayerInfo {
    var reader = ByteReader.init(payload);

    const id = try reader.readByte();
    _ = try reader.readByte(); // skin variant
    _ = try reader.readByte(); // hair
    const name = try reader.readString();
    _ = try reader.readByte(); // hair dye
    try reader.skip(3); // hide visuals 1, hide visuals 2, hide misc
    try reader.skip(7 * 3); // hair, skin, eye, shirt, undershirt, pants, shoe colors
    const difficulty_flags = try reader.readByte();

    return .{
        .id = id,
        .name = name,
        .difficulty_flags = difficulty_flags,
    };
}

fn parseInventorySlot(payload: []const u8) !InventorySlot {
    var reader = ByteReader.init(payload);

    return .{
        .player_id = try reader.readByte(),
        .slot = try reader.readU16Le(),
        .stack = try reader.readI16Le(),
        .prefix = try reader.readByte(),
        .item_net_id = try reader.readI16Le(),
    };
}

fn parseEssentialTilesRequest(payload: []const u8) !EssentialTilesRequest {
    var reader = ByteReader.init(payload);

    return .{
        .x = try reader.readI32Le(),
        .y = try reader.readI32Le(),
    };
}

fn parseSpawnRequest(payload: []const u8) !SpawnRequest {
    var reader = ByteReader.init(payload);

    const id = try reader.readByte();
    const x = try reader.readI16Le();
    const y = try reader.readI16Le();
    const respawn_time = try reader.readI32Le();
    var context: u8 = 0;

    if (reader.remaining() == 1) {
        context = try reader.readByte();
    } else if (reader.remaining() >= 4) {
        _ = try reader.readI16Le(); // number of PvE deaths in newer clients
        _ = try reader.readI16Le(); // number of PvP deaths in newer clients

        if (reader.remaining() >= 2) {
            _ = try reader.readByte(); // team in newer clients
            context = try reader.readByte();
        } else if (reader.remaining() == 1) {
            context = try reader.readByte();
        }
    }

    return .{
        .player_id = id,
        .x = x,
        .y = y,
        .respawn_time = respawn_time,
        .context = context,
    };
}

fn sendSetUserSlot(writer: anytype, id: u8) !void {
    var payload_buf: [1]u8 = undefined;
    var payload = ByteWriter.init(payload_buf[0..]);
    try payload.writeByte(id);

    try sendFrame(writer, packet_set_user_slot, payload.written());
    std.debug.print("sent Set User Slot: {d}\n", .{id});
}

fn sendWorldInfo(writer: anytype) !void {
    var payload_buf: [1024]u8 = undefined;
    var payload = ByteWriter.init(payload_buf[0..]);

    try payload.writeI32Le(13500); // time
    try payload.writeByte(1); // day time
    try payload.writeByte(0); // moon phase
    try payload.writeI16Le(world_width);
    try payload.writeI16Le(world_height);
    try payload.writeI16Le(spawn_x);
    try payload.writeI16Le(spawn_y);
    try payload.writeI16Le(world_surface);
    try payload.writeI16Le(rock_layer);
    try payload.writeI32Le(1); // world id
    try payload.writeString(world_name);
    try payload.writeByte(0); // game mode
    try payload.writeAll(&[_]u8{ 0x7a, 0x69, 0x67, 0x61, 0x72, 0x69, 0x61, 0, 0, 0, 0, 0, 0, 0, 0, 1 });
    try payload.writeU64Le(0); // world generator version
    try payload.writeByte(0); // moon type

    for (0..12) |_| try payload.writeByte(0); // background ids
    try payload.writeByte(0); // ice back style
    try payload.writeByte(0); // jungle back style
    try payload.writeByte(0); // hell back style
    try payload.writeF32Le(0); // wind speed
    try payload.writeByte(0); // clouds

    try payload.writeI32Le(50);
    try payload.writeI32Le(100);
    try payload.writeI32Le(150);
    for (0..4) |_| try payload.writeByte(0); // tree styles

    try payload.writeI32Le(50);
    try payload.writeI32Le(100);
    try payload.writeI32Le(150);
    for (0..4) |_| try payload.writeByte(0); // cave back styles

    for (0..12) |_| try payload.writeByte(0); // tree top styles
    try payload.writeF32Le(0); // rain
    for (0..7) |_| try payload.writeByte(0); // event flags

    try payload.writeI16Le(7); // copper
    try payload.writeI16Le(6); // iron
    try payload.writeI16Le(9); // silver
    try payload.writeI16Le(8); // gold
    try payload.writeI16Le(107); // cobalt
    try payload.writeI16Le(108); // mythril
    try payload.writeI16Le(111); // adamantite
    try payload.writeByte(0); // invasion type
    try payload.writeU64Le(0); // lobby id
    try payload.writeF32Le(0); // sandstorm severity

    try sendFrame(writer, packet_world_info, payload.written());
}

fn sendStatus(writer: anytype, status_max: i32, text: []const u8) !void {
    var payload_buf: [256]u8 = undefined;
    var payload = ByteWriter.init(payload_buf[0..]);

    try payload.writeI32Le(status_max);
    try payload.writeNetworkTextLiteral(text);
    try payload.writeByte(0); // status text flags

    try sendFrame(writer, packet_status, payload.written());
}

fn sendSection(writer: anytype) !void {
    var payload_buf: [max_out_payload_size]u8 = undefined;
    var payload = ByteWriter.init(payload_buf[0..]);

    try payload.writeByte(0); // uncompressed
    try payload.writeI32Le(0); // x start
    try payload.writeI32Le(0); // y start
    try payload.writeI16Le(world_width);
    try payload.writeI16Le(world_height);

    var tile_count: usize = 0;
    while (tile_count < @as(usize, @intCast(world_width)) * @as(usize, @intCast(world_height))) : (tile_count += 1) {
        try payload.writeByte(0); // empty tile flags
    }

    try payload.writeU16Le(0); // chest count
    try payload.writeU16Le(0); // sign count
    try payload.writeU16Le(0); // tile entity count

    try sendFrame(writer, packet_send_section, payload.written());
    std.debug.print("sent minimal section: {d}x{d}\n", .{ world_width, world_height });
}

fn sendSectionTileFrame(writer: anytype) !void {
    var payload_buf: [8]u8 = undefined;
    var payload = ByteWriter.init(payload_buf[0..]);

    try payload.writeI16Le(0);
    try payload.writeI16Le(0);
    try payload.writeI16Le(world_width - 1);
    try payload.writeI16Le(world_height - 1);

    try sendFrame(writer, packet_section_tile_frame, payload.written());
}

test "parse legacy player info" {
    var buf: [64]u8 = undefined;
    var writer = ByteWriter.init(buf[0..]);

    try writer.writeByte(0);
    try writer.writeByte(1);
    try writer.writeByte(2);
    try writer.writeString("dev");
    try writer.writeByte(0);
    try writer.writeAll(&[_]u8{ 0, 0, 0 });
    for (0..21) |_| try writer.writeByte(0);
    try writer.writeByte(1);

    const info = try parseLegacyPlayerInfo(writer.written());
    try std.testing.expectEqual(@as(u8, 0), info.id);
    try std.testing.expectEqualStrings("dev", info.name);
    try std.testing.expectEqual(@as(u8, 1), info.difficulty_flags);
}

test "parse spawn request legacy context" {
    var buf: [16]u8 = undefined;
    var writer = ByteWriter.init(buf[0..]);

    try writer.writeByte(0);
    try writer.writeI16Le(100);
    try writer.writeI16Le(75);
    try writer.writeI32Le(0);
    try writer.writeByte(1);

    const request = try parseSpawnRequest(writer.written());
    try std.testing.expectEqual(@as(u8, 0), request.player_id);
    try std.testing.expectEqual(@as(i16, 100), request.x);
    try std.testing.expectEqual(@as(i16, 75), request.y);
    try std.testing.expectEqual(@as(u8, 1), request.context);
}

test "parse spawn request with death counts and team" {
    var buf: [16]u8 = undefined;
    var writer = ByteWriter.init(buf[0..]);

    try writer.writeByte(0);
    try writer.writeI16Le(100);
    try writer.writeI16Le(75);
    try writer.writeI32Le(0);
    try writer.writeI16Le(2);
    try writer.writeI16Le(3);
    try writer.writeByte(0);
    try writer.writeByte(1);

    const request = try parseSpawnRequest(writer.written());
    try std.testing.expectEqual(@as(u8, 0), request.player_id);
    try std.testing.expectEqual(@as(i32, 0), request.respawn_time);
    try std.testing.expectEqual(@as(u8, 1), request.context);
}
