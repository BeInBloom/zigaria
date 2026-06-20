const std = @import("std");
const net = std.Io.net;
const protocol = @import("protocol.zig");

const default_listen_port: u16 = 7777;
const default_target_port: u16 = 7778;

const ProxyConfig = struct {
    listen_port: u16 = default_listen_port,
    target_port: u16 = default_target_port,
};

const SharedLog = struct {
    mutex: std.Io.Mutex = .init,
    seq: usize = 0,
};

const PipeContext = struct {
    io: std.Io,
    direction: []const u8,
    source: net.Stream,
    dest: net.Stream,
    raw_file: std.Io.File,
    log: *SharedLog,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const config = try parseArgs(args);

    const listen_addr = try net.IpAddress.parseIp4("127.0.0.1", config.listen_port);
    const target_addr = try net.IpAddress.parseIp4("127.0.0.1", config.target_port);

    var server = try listen_addr.listen(io, .{
        .mode = .stream,
        .protocol = .tcp,
    });
    defer server.deinit(io);

    std.debug.print(
        "proxy listening on 127.0.0.1:{d}, forwarding to 127.0.0.1:{d}\n",
        .{ config.listen_port, config.target_port },
    );

    while (true) {
        const client = try server.accept(io);
        errdefer client.close(io);

        const upstream = try target_addr.connect(io, .{
            .mode = .stream,
            .protocol = .tcp,
        });
        errdefer upstream.close(io);

        std.debug.print("client connected, upstream connected\n", .{});

        try std.Io.Dir.cwd().createDirPath(io, "captures");
        const c2s_file = try std.Io.Dir.cwd().createFile(io, "captures/client_to_server.bin", .{});
        defer c2s_file.close(io);
        const s2c_file = try std.Io.Dir.cwd().createFile(io, "captures/server_to_client.bin", .{});
        defer s2c_file.close(io);

        var log: SharedLog = .{};
        var c2s: PipeContext = .{
            .io = io,
            .direction = "C->S",
            .source = client,
            .dest = upstream,
            .raw_file = c2s_file,
            .log = &log,
        };
        var s2c: PipeContext = .{
            .io = io,
            .direction = "S->C",
            .source = upstream,
            .dest = client,
            .raw_file = s2c_file,
            .log = &log,
        };

        var c2s_thread = try std.Thread.spawn(.{}, pipeFrames, .{&c2s});
        var s2c_thread = try std.Thread.spawn(.{}, pipeFrames, .{&s2c});

        c2s_thread.join();
        s2c_thread.join();

        client.close(io);
        upstream.close(io);

        std.debug.print("proxy session closed\n", .{});
    }
}

fn parseArgs(args: []const []const u8) !ProxyConfig {
    var config: ProxyConfig = .{};

    if (args.len >= 2) {
        config.listen_port = try std.fmt.parseInt(u16, args[1], 10);
    }
    if (args.len >= 3) {
        config.target_port = try std.fmt.parseInt(u16, args[2], 10);
    }

    return config;
}

fn pipeFrames(ctx: *PipeContext) void {
    pipeFramesInner(ctx) catch |err| {
        logPipeError(ctx, err);
    };

    ctx.source.shutdown(ctx.io, .both) catch {};
    ctx.dest.shutdown(ctx.io, .both) catch {};
}

fn pipeFramesInner(ctx: *PipeContext) !void {
    var read_buf: [4096]u8 = undefined;
    var reader_state = ctx.source.reader(ctx.io, &read_buf);
    const reader = &reader_state.interface;

    var write_buf: [4096]u8 = undefined;
    var writer_state = ctx.dest.writer(ctx.io, &write_buf);
    const writer = &writer_state.interface;

    var payload_buf: [protocol.max_payload_size]u8 = undefined;

    while (true) {
        const frame = protocol.readFrame(reader, payload_buf[0..]) catch |err| switch (err) {
            error.EndOfStream => return,
            else => return err,
        };

        try logFrame(ctx, frame.id, frame.payload);
        try writeRawFrame(ctx.raw_file, ctx.io, frame.id, frame.payload);
        try protocol.sendFrame(writer, frame.id, frame.payload);
    }
}

fn writeRawFrame(file: std.Io.File, io: std.Io, packet_id: u8, payload: []const u8) !void {
    if (payload.len + 3 > std.math.maxInt(u16)) return error.PacketTooLarge;

    const packet_len: u16 = @intCast(payload.len + 3);
    var header: [3]u8 = undefined;
    header[0] = @truncate(packet_len);
    header[1] = @truncate(packet_len >> 8);
    header[2] = packet_id;

    try file.writeStreamingAll(io, &header);
    try file.writeStreamingAll(io, payload);
}

fn logFrame(ctx: *PipeContext, packet_id: u8, payload: []const u8) !void {
    ctx.log.mutex.lockUncancelable(ctx.io);
    defer ctx.log.mutex.unlock(ctx.io);

    ctx.log.seq += 1;
    const preview_len = @min(payload.len, 32);

    std.debug.print(
        "{d:0>5} {s} id={d} len={d} payload={d} preview=",
        .{ ctx.log.seq, ctx.direction, packet_id, payload.len + 3, payload.len },
    );
    for (payload[0..preview_len]) |byte| {
        std.debug.print("{x:0>2}", .{byte});
    }
    if (payload.len > preview_len) {
        std.debug.print("...", .{});
    }
    std.debug.print("\n", .{});
}

fn logPipeError(ctx: *PipeContext, err: anyerror) void {
    ctx.log.mutex.lockUncancelable(ctx.io);
    defer ctx.log.mutex.unlock(ctx.io);

    std.debug.print("{s} pipe ended: {}\n", .{ ctx.direction, err });
}
