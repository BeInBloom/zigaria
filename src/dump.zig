const std = @import("std");
const protocol = @import("protocol.zig");

const max_dump_size = 64 * 1024 * 1024;
const default_preview_len = 32;

const DumpConfig = struct {
    preview_len: usize = default_preview_len,
    decode: bool = true,
    limit: ?usize = null,
    has_id_filter: bool = false,
    id_filter: [256]bool = [_]bool{false} ** 256,
    paths: []const []const u8,
};

const FrameView = struct {
    index: usize,
    offset: usize,
    len: u16,
    id: u8,
    payload: []const u8,
};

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

const WorldInfo = struct {
    time: i32,
    day_time: bool,
    moon_phase: u8,
    max_tiles_x: i16,
    max_tiles_y: i16,
    spawn_x: i16,
    spawn_y: i16,
    world_surface: i16,
    rock_layer: i16,
    world_id: i32,
    name: []const u8,
    game_mode: u8,
};

const Status = struct {
    max: i32,
    text_mode: u8,
    text: []const u8,
    flags: u8,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const config = parseArgs(args) catch |err| {
        printUsage(args[0]);
        return err;
    };

    for (config.paths, 0..) |path, i| {
        if (i != 0) std.debug.print("\n", .{});
        try dumpFile(io, arena, config, path);
    }
}

fn parseArgs(args: []const []const u8) !DumpConfig {
    var preview_len: usize = default_preview_len;
    var decode = true;
    var limit: ?usize = null;
    var has_id_filter = false;
    var id_filter = [_]bool{false} ** 256;
    var first_path: usize = args.len;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--")) {
            first_path = i + 1;
            break;
        } else if (std.mem.eql(u8, arg, "--no-decode")) {
            decode = false;
        } else if (std.mem.eql(u8, arg, "--preview")) {
            i += 1;
            if (i >= args.len) return error.MissingPreviewLength;
            preview_len = try std.fmt.parseInt(usize, args[i], 10);
        } else if (std.mem.startsWith(u8, arg, "--preview=")) {
            preview_len = try std.fmt.parseInt(usize, arg["--preview=".len..], 10);
        } else if (std.mem.eql(u8, arg, "--limit")) {
            i += 1;
            if (i >= args.len) return error.MissingLimit;
            limit = try std.fmt.parseInt(usize, args[i], 10);
        } else if (std.mem.startsWith(u8, arg, "--limit=")) {
            limit = try std.fmt.parseInt(usize, arg["--limit=".len..], 10);
        } else if (std.mem.eql(u8, arg, "--ids")) {
            i += 1;
            if (i >= args.len) return error.MissingIds;
            try parseIdFilter(args[i], &id_filter);
            has_id_filter = true;
        } else if (std.mem.startsWith(u8, arg, "--ids=")) {
            try parseIdFilter(arg["--ids=".len..], &id_filter);
            has_id_filter = true;
        } else if (std.mem.startsWith(u8, arg, "-")) {
            return error.UnknownArgument;
        } else {
            first_path = i;
            break;
        }
    }

    if (first_path >= args.len) return error.MissingPath;

    return .{
        .preview_len = preview_len,
        .decode = decode,
        .limit = limit,
        .has_id_filter = has_id_filter,
        .id_filter = id_filter,
        .paths = args[first_path..],
    };
}

fn printUsage(program_name: []const u8) void {
    std.debug.print(
        \\usage: {s} [--preview N] [--limit N] [--ids 10,49,129] [--no-decode] <capture.bin>...
        \\
        \\examples:
        \\  zig build dump -- captures/server_to_client.bin
        \\  zig build dump -- --ids 10,49,129 captures/server_to_client.bin
        \\  make dump ARGS="--preview 64 captures/client_to_server.bin captures/server_to_client.bin"
        \\
    , .{program_name});
}

fn parseIdFilter(value: []const u8, id_filter: *[256]bool) !void {
    if (value.len == 0) return error.InvalidIds;

    var saw_id = false;
    var parts = std.mem.splitScalar(u8, value, ',');
    while (parts.next()) |part| {
        if (part.len == 0) return error.InvalidIds;
        const id = try std.fmt.parseInt(u8, part, 10);
        id_filter[id] = true;
        saw_id = true;
    }

    if (!saw_id) return error.InvalidIds;
}

fn dumpFile(io: std.Io, allocator: std.mem.Allocator, config: DumpConfig, path: []const u8) !void {
    const data = try std.Io.Dir.cwd().readFileAlloc(
        io,
        path,
        allocator,
        .limited(max_dump_size),
    );

    const direction = inferDirection(path);
    var frame_count: usize = 0;
    var printed_count: usize = 0;
    var offset: usize = 0;

    std.debug.print("== {s} ({d} bytes, direction={s}) ==\n", .{ path, data.len, direction });

    while (offset < data.len) {
        const frame = parseFrame(data, offset, frame_count + 1) catch |err| {
            std.debug.print("parse error at offset=0x{x}: {}\n", .{ offset, err });
            return err;
        };

        if (shouldPrintFrame(config, frame.id)) {
            try printFrame(frame, direction, config);
            printed_count += 1;
        }

        frame_count += 1;
        offset += frame.len;

        if (config.limit) |limit| {
            if (printed_count >= limit) break;
        }
    }

    std.debug.print("frames: {d}, printed: {d}\n", .{ frame_count, printed_count });
}

fn shouldPrintFrame(config: DumpConfig, id: u8) bool {
    return !config.has_id_filter or config.id_filter[id];
}

fn parseFrame(data: []const u8, offset: usize, index: usize) !FrameView {
    if (data.len - offset < 3) return error.TruncatedHeader;

    const len =
        @as(u16, data[offset]) |
        (@as(u16, data[offset + 1]) << 8);
    if (len < 3) return error.InvalidPacketLength;

    const end = offset + @as(usize, len);
    if (end > data.len) return error.TruncatedPayload;

    return .{
        .index = index,
        .offset = offset,
        .len = len,
        .id = data[offset + 2],
        .payload = data[offset + 3 .. end],
    };
}

fn printFrame(frame: FrameView, direction: []const u8, config: DumpConfig) !void {
    std.debug.print(
        "{d:0>5} {s} off=0x{x:0>6} id={d: >3} {s:<28} len={d: >5} payload={d: >5} preview=",
        .{
            frame.index,
            direction,
            frame.offset,
            frame.id,
            protocol.packetName(frame.id),
            frame.len,
            frame.payload.len,
        },
    );
    printHexPreview(frame.payload, config.preview_len);

    if (config.decode) {
        printDecoded(frame.id, frame.payload) catch |err| {
            std.debug.print(" decode_error={}", .{err});
        };
    }

    std.debug.print("\n", .{});
}

fn printHexPreview(payload: []const u8, preview_len: usize) void {
    const len = @min(payload.len, preview_len);
    for (payload[0..len]) |byte| {
        std.debug.print("{x:0>2}", .{byte});
    }
    if (payload.len > len) std.debug.print("...", .{});
}

fn printDecoded(id: u8, payload: []const u8) !void {
    switch (id) {
        protocol.packet_connect_request => {
            var reader = protocol.ByteReader.init(payload);
            const version = try reader.readString();
            std.debug.print(" version=\"{s}\"", .{version});
            try printRemaining(reader.remaining());
        },
        protocol.packet_set_user_slot => {
            if (payload.len >= 1) {
                std.debug.print(" player_id={d}", .{payload[0]});
            }
            if (payload.len > 1) {
                std.debug.print(" extra=", .{});
                printHexPreview(payload[1..], payload.len - 1);
            }
        },
        protocol.packet_player_info => {
            const info = try parsePlayerInfo(payload);
            std.debug.print(
                " player_id={d} name=\"{s}\" difficulty_flags=0x{x}",
                .{ info.id, info.name, info.difficulty_flags },
            );
        },
        protocol.packet_player_inventory_slot => {
            const slot = try parseInventorySlot(payload);
            std.debug.print(
                " player_id={d} slot={d} stack={d} prefix={d} item_net_id={d}",
                .{ slot.player_id, slot.slot, slot.stack, slot.prefix, slot.item_net_id },
            );
        },
        protocol.packet_request_world_data => {
            if (payload.len == 0) {
                std.debug.print(" empty", .{});
            } else {
                try printRemaining(payload.len);
            }
        },
        protocol.packet_world_info => {
            const info = try parseWorldInfo(payload);
            std.debug.print(
                " world=\"{s}\" size={d}x{d} spawn=({d},{d}) surface={d} rock={d} time={d} day={} moon={d} mode={d} world_id={d}",
                .{
                    info.name,
                    info.max_tiles_x,
                    info.max_tiles_y,
                    info.spawn_x,
                    info.spawn_y,
                    info.world_surface,
                    info.rock_layer,
                    info.time,
                    info.day_time,
                    info.moon_phase,
                    info.game_mode,
                    info.world_id,
                },
            );
        },
        protocol.packet_request_essential_tiles => {
            const request = try parseEssentialTilesRequest(payload);
            std.debug.print(" x={d} y={d}", .{ request.x, request.y });
        },
        protocol.packet_status => {
            const status = try parseStatus(payload);
            std.debug.print(
                " max={d} text_mode={d} text=\"{s}\" flags=0x{x}",
                .{ status.max, status.text_mode, status.text, status.flags },
            );
        },
        protocol.packet_send_section => {
            std.debug.print(" compressed_or_raw_bytes={d}", .{payload.len});
        },
        protocol.packet_section_tile_frame => {
            if (payload.len >= 8) {
                var reader = protocol.ByteReader.init(payload);
                const x0 = try reader.readI16Le();
                const y0 = try reader.readI16Le();
                const x1 = try reader.readI16Le();
                const y1 = try reader.readI16Le();
                std.debug.print(" rect=({d},{d})..({d},{d})", .{ x0, y0, x1, y1 });
                try printRemaining(reader.remaining());
            }
        },
        protocol.packet_spawn_player => {
            const request = try parseSpawnRequest(payload);
            std.debug.print(
                " player_id={d} x={d} y={d} respawn_time={d} context={d}",
                .{ request.player_id, request.x, request.y, request.respawn_time, request.context },
            );
        },
        protocol.packet_time => {
            if (payload.len >= 7) {
                var reader = protocol.ByteReader.init(payload);
                const day_time = (try reader.readByte()) != 0;
                const time = try reader.readI32Le();
                const sun_mod_y = try reader.readI16Le();
                const moon_mod_y = if (reader.remaining() >= 2) try reader.readI16Le() else 0;
                std.debug.print(
                    " day={} time={d} sun_mod_y={d} moon_mod_y={d}",
                    .{ day_time, time, sun_mod_y, moon_mod_y },
                );
                try printRemaining(reader.remaining());
            }
        },
        protocol.packet_complete_connection_and_spawn,
        protocol.packet_finished_connecting_to_server,
        => {
            if (payload.len == 0) {
                std.debug.print(" empty", .{});
            } else {
                try printRemaining(payload.len);
            }
        },
        68 => {
            var reader = protocol.ByteReader.init(payload);
            const uuid = try reader.readString();
            std.debug.print(" uuid=\"{s}\"", .{uuid});
            try printRemaining(reader.remaining());
        },
        82 => {
            try printNetModuleSummary(payload);
        },
        else => {},
    }
}

fn parsePlayerInfo(payload: []const u8) !PlayerInfo {
    return parseCurrentPlayerInfo(payload) catch parseLegacyPlayerInfo(payload);
}

fn parseCurrentPlayerInfo(payload: []const u8) !PlayerInfo {
    var reader = protocol.ByteReader.init(payload);

    const id = try reader.readByte();
    _ = try reader.readByte();
    _ = try reader.readByte();
    _ = try reader.readF32Le();
    _ = try reader.readByte();
    const name = try reader.readString();
    _ = try reader.readByte();
    _ = try reader.readU16Le();
    _ = try reader.readByte();
    try reader.skip(7 * 3);
    const difficulty_flags = try reader.readByte();

    return .{
        .id = id,
        .name = name,
        .difficulty_flags = difficulty_flags,
    };
}

fn parseLegacyPlayerInfo(payload: []const u8) !PlayerInfo {
    var reader = protocol.ByteReader.init(payload);

    const id = try reader.readByte();
    _ = try reader.readByte();
    _ = try reader.readByte();
    const name = try reader.readString();
    _ = try reader.readByte();
    try reader.skip(3);
    try reader.skip(7 * 3);
    const difficulty_flags = try reader.readByte();

    return .{
        .id = id,
        .name = name,
        .difficulty_flags = difficulty_flags,
    };
}

fn parseInventorySlot(payload: []const u8) !InventorySlot {
    var reader = protocol.ByteReader.init(payload);

    return .{
        .player_id = try reader.readByte(),
        .slot = try reader.readU16Le(),
        .stack = try reader.readI16Le(),
        .prefix = try reader.readByte(),
        .item_net_id = try reader.readI16Le(),
    };
}

fn parseEssentialTilesRequest(payload: []const u8) !EssentialTilesRequest {
    var reader = protocol.ByteReader.init(payload);

    return .{
        .x = try reader.readI32Le(),
        .y = try reader.readI32Le(),
    };
}

fn parseSpawnRequest(payload: []const u8) !SpawnRequest {
    var reader = protocol.ByteReader.init(payload);

    const id = try reader.readByte();
    const x = try reader.readI16Le();
    const y = try reader.readI16Le();
    const respawn_time = try reader.readI32Le();
    var context: u8 = 0;

    if (reader.remaining() == 1) {
        context = try reader.readByte();
    } else if (reader.remaining() >= 4) {
        _ = try reader.readI16Le();
        _ = try reader.readI16Le();

        if (reader.remaining() >= 2) {
            _ = try reader.readByte();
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

fn parseWorldInfo(payload: []const u8) !WorldInfo {
    var reader = protocol.ByteReader.init(payload);

    const time = try reader.readI32Le();
    const day_time = (try reader.readByte()) != 0;
    const moon_phase = try reader.readByte();
    const max_tiles_x = try reader.readI16Le();
    const max_tiles_y = try reader.readI16Le();
    const spawn_x = try reader.readI16Le();
    const spawn_y = try reader.readI16Le();
    const world_surface = try reader.readI16Le();
    const rock_layer = try reader.readI16Le();
    const world_id = try reader.readI32Le();
    const name = try reader.readString();
    const game_mode = try reader.readByte();

    return .{
        .time = time,
        .day_time = day_time,
        .moon_phase = moon_phase,
        .max_tiles_x = max_tiles_x,
        .max_tiles_y = max_tiles_y,
        .spawn_x = spawn_x,
        .spawn_y = spawn_y,
        .world_surface = world_surface,
        .rock_layer = rock_layer,
        .world_id = world_id,
        .name = name,
        .game_mode = game_mode,
    };
}

fn parseStatus(payload: []const u8) !Status {
    var reader = protocol.ByteReader.init(payload);

    const max = try reader.readI32Le();
    const text_mode = try reader.readByte();
    const text = switch (text_mode) {
        0, 2 => try reader.readString(),
        else => "",
    };
    const flags = if (reader.remaining() >= 1) try reader.readByte() else 0;

    return .{
        .max = max,
        .text_mode = text_mode,
        .text = text,
        .flags = flags,
    };
}

fn printNetModuleSummary(payload: []const u8) !void {
    if (payload.len < 2) {
        try printRemaining(payload.len);
        return;
    }

    var reader = protocol.ByteReader.init(payload);
    const module_id = try reader.readU16Le();
    std.debug.print(" module_id={d}", .{module_id});

    if (reader.remaining() >= 2) {
        const message_id = try reader.readU16Le();
        std.debug.print(" message_id={d}", .{message_id});
    }

    try printRemaining(reader.remaining());
}

fn inferDirection(path: []const u8) []const u8 {
    if (std.mem.indexOf(u8, path, "client_to_server") != null) return "C->S";
    if (std.mem.indexOf(u8, path, "server_to_client") != null) return "S->C";
    return "?";
}

fn printRemaining(len: usize) !void {
    if (len != 0) {
        std.debug.print(" remaining={d}", .{len});
    }
}

test "parse raw frame" {
    const data = [_]u8{ 5, 0, protocol.packet_set_user_slot, 7, 9 };
    const frame = try parseFrame(&data, 0, 1);

    try std.testing.expectEqual(@as(usize, 1), frame.index);
    try std.testing.expectEqual(@as(usize, 0), frame.offset);
    try std.testing.expectEqual(@as(u16, 5), frame.len);
    try std.testing.expectEqual(protocol.packet_set_user_slot, frame.id);
    try std.testing.expectEqualSlices(u8, &.{ 7, 9 }, frame.payload);
}

test "infer capture direction from path" {
    try std.testing.expectEqualStrings("C->S", inferDirection("captures/client_to_server.bin"));
    try std.testing.expectEqualStrings("S->C", inferDirection("captures/server_to_client.bin"));
    try std.testing.expectEqualStrings("?", inferDirection("capture.bin"));
}

test "parse comma-separated id filter" {
    var filter = [_]bool{false} ** 256;

    try parseIdFilter("10,49,129", &filter);

    try std.testing.expect(filter[10]);
    try std.testing.expect(filter[49]);
    try std.testing.expect(filter[129]);
    try std.testing.expect(!filter[9]);
}
