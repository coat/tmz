pub const Map = @import("Map.zig");
pub const Layer = layer.Layer;
pub const Object = object.Object;
pub const Point = object.Point;
pub const Text = object.Text;
pub const Tileset = tileset.Tileset;
pub const Tile = tileset.Tile;
pub const Frame = tileset.Frame;
pub const Property = @import("Property.zig");

pub const Color = extern struct {
    a: u8 = 0,
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,

    pub fn jsonParseFromValue(_: std.mem.Allocator, source: std.json.Value, _: std.json.ParseOptions) !@This() {
        if (source != .string) return error.UnexpectedToken;
        return try parse(source.string);
    }

    /// Parses a hex-formatted color (`#RRGGBB`, `#AARRGGBB`, `RRGGBB`, or
    /// `AARRGGBB`). When alpha is omitted it defaults to `0xff` (opaque).
    pub fn parse(color_str: []const u8) !Color {
        const hex = if (color_str.len > 0 and color_str[0] == '#') color_str[1..] else color_str;
        return switch (hex.len) {
            6 => blk: {
                var rgb: [3]u8 = undefined;
                _ = std.fmt.hexToBytes(&rgb, hex) catch return error.UnexpectedToken;
                break :blk .{ .a = 0xff, .r = rgb[0], .g = rgb[1], .b = rgb[2] };
            },
            8 => blk: {
                var argb: [4]u8 = undefined;
                _ = std.fmt.hexToBytes(&argb, hex) catch return error.UnexpectedToken;
                break :blk .{ .a = argb[0], .r = argb[1], .g = argb[2], .b = argb[3] };
            },
            else => error.UnexpectedToken,
        };
    }
};

test "Color is parsed from string" {
    const full_color = "#ccaaffee";
    const expected_full_color: Color = .{
        .a = 0xcc,
        .r = 0xaa,
        .g = 0xff,
        .b = 0xee,
    };

    try std.testing.expectEqual(expected_full_color, try Color.parse(full_color));

    const no_alpha_color = "#bbaadd";
    const expected_no_alpha_color: Color = .{
        .a = 0xff,
        .r = 0xbb,
        .g = 0xaa,
        .b = 0xdd,
    };

    try std.testing.expectEqual(expected_no_alpha_color, try Color.parse(no_alpha_color));

    const weird_color = "#DeaDBeeF";
    const expected_weird_color: Color = .{
        .a = 0xde,
        .r = 0xad,
        .g = 0xbe,
        .b = 0xef,
    };

    try std.testing.expectEqual(expected_weird_color, try Color.parse(weird_color));

    try std.testing.expectError(error.UnexpectedToken, Color.parse("##bbaabbee"));
    try std.testing.expectError(error.UnexpectedToken, Color.parse("#11#22#33"));
    try std.testing.expectError(error.UnexpectedToken, Color.parse("#12345"));
    try std.testing.expectError(error.UnexpectedToken, Color.jsonParseFromValue(std.testing.allocator, .{ .integer = 0 }, .{}));
}

pub const layer = @import("layer.zig");
pub const object = @import("object.zig");
pub const tileset = @import("tileset.zig");

test {
    std.testing.refAllDecls(@This());
}

/// Default maximum size for JSON files read via `std.Io.Dir`.
pub const default_max_file_bytes: Io.Limit = .limited(64 * 1024 * 1024);

/// Reads an entire file from `dir` into a newly allocated buffer owned by the caller.
pub fn readFileAlloc(io: Io, dir: Io.Dir, path: []const u8, allocator: std.mem.Allocator) ![]u8 {
    return dir.readFileAlloc(io, path, allocator, default_max_file_bytes);
}

const std = @import("std");
const Io = std.Io;
