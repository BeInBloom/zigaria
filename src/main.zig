const std = @import("std");
const net = std.Io.net;

const port: u16 = 7777;
const max_payload_size: usize = 4096;

const Frame = struct {
    id: u8,
    payload: []u8,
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

    var payload_buf: [max_payload_size]u8 = undefined;

    while (true) {
        const frame = readFrame(reader, payload_buf[0..]) catch |err| switch (err) {
            error.EndOfStream => return,
            else => return err,
        };

        std.debug.print(
            "packet_id = {d}, payload_len = {d}\n",
            .{ frame.id, frame.payload.len },
        );

        switch (frame.id) {
            1 => {
                std.debug.print("Connect Request\n", .{});
            },
            else => {
                std.debug.print("Unhandled packet: {d}\n", .{frame.id});
            },
        }
    }
}

fn readFrame(reader: anytype, payload_buf: []u8) !Frame {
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
