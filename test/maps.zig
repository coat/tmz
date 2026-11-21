test "initFromSlice" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const test_map = @embedFile("map.tmj");

    const allocator = std.testing.allocator;

    var map = try Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    try baseTests(&map);
    try templateObjectTests(&map);
}

test "initFromFile" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;

    const test_maps = [_][]const u8{
        "map.tmj",
        "map-base64-none.tmj",
        "map-base64-gzip.tmj",
        "map-base64-zlib.tmj",
        "map-base64-zstd.tmj",
    };

    for (test_maps) |test_map| {
        var map = try Map.initFromFile(io, test_dir, allocator, test_map);
        defer map.deinit(allocator);

        try regularMapTests(&map);
    }
}

test "initFromFile resolves external references relative to map directory" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var map = try Map.initFromFile(io, .cwd(), allocator, "test/map.tmj");
    defer map.deinit(allocator);

    try baseTests(&map);
    try templateObjectTests(&map);
}

fn regularMapTests(map: *const Map) !void {
    try baseTests(map);

    try expectEqual(false, map.infinite);

    const layer = map.findLayer("Tile Layer 1").?;
    try expectEqual(1, layer.content.tile_layer.data[0]);
}

test "infinite maps" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;

    const test_maps = [_][]const u8{
        "map-infinite-csv.tmj",
        "map-infinite-base64-zstd.tmj",
    };

    for (test_maps) |test_map| {
        var map = try Map.initFromFile(io, test_dir, allocator, test_map);
        defer map.deinit(allocator);

        try infiniteMapTests(&map);
    }
}

test "negative coordinate infinite maps" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;

    const test_maps = [_][]const u8{
        "map-infinite-csv-negative.tmj",
        "map-infinite-base64-zstd-negative.tmj",
    };

    for (test_maps) |test_map| {
        var map = try Map.initFromFile(io, test_dir, allocator, test_map);
        defer map.deinit(allocator);

        try expectEqual(true, map.infinite);

        const layer = map.findLayer("ground").?;
        const chunks = layer.content.tile_layer.chunks.?;
        try expectEqual(2, chunks.len);
        try expectEqual(7, chunks[1].data[0]);
        try expectEqual(0, chunks[0].data[0]);
        try expectEqual(4, chunks[0].data[chunks[0].data.len - 1]);
    }
}

fn infiniteMapTests(map: *const Map) !void {
    try baseTests(map);

    try expectEqual(true, map.infinite);

    const layer = map.findLayer("ground").?;
    try expectEqual(7, layer.content.tile_layer.chunks.?[0].data[0]);
}

fn baseTests(map: *const Map) !void {
    try expectEqual(0xaa, map.background_color.?.a);
    try expectEqual(0xbb, map.background_color.?.r);
    try expectEqual(0xcc, map.background_color.?.g);

    try expectEqualStrings("bar", map.class.?);
    try expectEqual(30, map.height);
    try expectEqual(30, map.width);
    try expectEqual(.orthogonal, map.orientation);
    try expectEqual(16, map.tile_width);
    try expectEqual(16, map.tile_height);

    try expectEqual(2, map.tilesets.len);

    const tileset_ref = &map.tilesets[0];
    try expectEqual(1, tileset_ref.first_gid);
    try expectEqualStrings("source_tileset.tsj", tileset_ref.source.?);
    try expectEqualStrings("tilemap.png", tileset_ref.tileset.image.?);

    const bad_tile = map.getTile(0);
    try expectEqual(null, bad_tile);

    const foo = map.getTile(2).?;
    try expectEqual(2 - tileset_ref.first_gid, foo.tile.id);
    try expectEqual(16, foo.tile.x);
    try expectEqual(0, foo.tile.y);

    const result = map.getTile(4).?;
    try expectEqual(3, result.tile.id);
    try expectEqual(16, result.tile.x);
    try expectEqual(16, result.tile.y);
    try expectEqual(16, result.tile.width);
    try expectEqual(16, result.tile.height);

    try expectEqual(tileset_ref.first_gid, result.first_gid);
    try expectEqual(&tileset_ref.tileset, result.tileset);

    try expectEqual(480, map.pixelWidth());
    try expectEqual(480, map.pixelHeight());

    const properties = map.properties;
    try expectEqual(1, properties.size);

    const prop = properties.get("test_property").?;
    try expectEqualStrings("test_property", prop.name);
    try expectEqual(.string, prop.type);
    try expectEqualStrings("test_value", prop.value.string);
}

fn templateObjectTests(map: *const Map) !void {
    const obj = map.findObject("template_instance").?;

    // Instance overrides template's name "oh"
    try expectEqualStrings("template_instance", obj.name);
    // Instance width=80 overrides template width=100
    try expectEqual(80.0, obj.width);
    // height not in instance → inherited from template (84)
    try expectEqual(84.0, obj.height);
    // rotation not in instance → inherited from template (0)
    try expectEqual(0.0, obj.rotation);
    try expectEqual(true, obj.visible);
    try expectEqual(246.0, obj.x);
    try expectEqual(161.0, obj.y);
    try expectEqual(.rectangle, obj.type);

    // Both template and instance properties present
    try expectEqual(2, obj.properties.size);
    const template_prop = obj.properties.get("test").?;
    try expectEqual(.bool, template_prop.type);
    try expectEqual(true, template_prop.value.bool);
    const instance_prop = obj.properties.get("instance_prop").?;
    try expectEqual(.bool, instance_prop.type);
    try expectEqual(true, instance_prop.value.bool);
}

test "getTile with multiple tilesets" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const test_map = @embedFile("map.tmj");

    var map = try Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    try expectEqual(null, map.getTile(0));

    const tile_from_first = map.getTile(2).?;
    try expectEqual(1, tile_from_first.tile.id);
    try expectEqual(1, tile_from_first.first_gid);

    const tile_from_second = map.getTile(5).?;
    try expectEqual(0, tile_from_second.tile.id);
    try expectEqual(5, tile_from_second.first_gid);

    try expectEqual(null, map.getTile(9999));
}

test "findObject" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const test_map = @embedFile("map.tmj");

    var map = try Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    const object = map.findObject("hello").?;
    try expectEqualStrings("hello", object.name);
    try expectEqual(70.0, object.x);
    try expectEqual(44.0, object.y);

    try expectEqual(null, map.findObject("non_existent"));
}

test "findLayerByClass" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const test_map = @embedFile("map.tmj");

    var map = try Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    const layer = map.findLayerByClass("bar").?;
    try expectEqualStrings("Tile Layer 1", layer.name);
    try expectEqualStrings("bar", layer.class.?);

    const obj_layer = map.findLayerByClass("objects_class").?;
    try expectEqualStrings("Object Layer 1", obj_layer.name);

    try expectEqual(null, map.findLayerByClass("non_existent"));
}

test "findLayersByClass" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const test_map = @embedFile("map.tmj");

    var map = try Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    var results: std.ArrayList(*const tmz.Layer) = .empty;
    defer results.deinit(allocator);

    try map.findLayersByClass(allocator, "bar", &results);
    try expectEqual(1, results.items.len);
    try expectEqualStrings("Tile Layer 1", results.items[0].name);

    var no_results: std.ArrayList(*const tmz.Layer) = .empty;
    defer no_results.deinit(allocator);

    try map.findLayersByClass(allocator, "non_existent", &no_results);
    try expectEqual(0, no_results.items.len);
}

test "Gid decodes Tiled high flip/rotation flag bits" {
    const h = Map.Gid.fromInt(0x8000_0005);
    try expectEqual(5, h.gid);
    try expectEqual(true, h.flags.flipped_horizontally);
    try expectEqual(false, h.flags.flipped_vertically);
    try expectEqual(false, h.flags.flipped_diagonally);
    try expectEqual(false, h.flags.rotated_120);

    const v = Map.Gid.fromInt(0x4000_0002);
    try expectEqual(2, v.gid);
    try expectEqual(true, v.flags.flipped_vertically);

    const d = Map.Gid.fromInt(0x2000_0003);
    try expectEqual(3, d.gid);
    try expectEqual(true, d.flags.flipped_diagonally);

    const r = Map.Gid.fromInt(0x1000_0004);
    try expectEqual(4, r.gid);
    try expectEqual(true, r.flags.rotated_120);
}

test "getTile strips flip and rotation flags" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    var map = try Map.initFromSlice(io, test_dir, allocator, @embedFile("map.tmj"));
    defer map.deinit(allocator);

    const flagged_gid: u32 = 2 | 0x8000_0000 | 0x4000_0000;
    const result = map.getTile(flagged_gid).?;
    try expectEqual(1, result.tile.id);
    try expectEqual(1, result.first_gid);
    try expectEqual(true, result.flags.flipped_horizontally);
    try expectEqual(true, result.flags.flipped_vertically);
    try expectEqual(false, result.flags.flipped_diagonally);
    try expectEqual(false, result.flags.rotated_120);

    // Flags with zero tile ID should still return null.
    try expectEqual(null, map.getTile(0x8000_0000));
}

test "layers preserve draw order and allow duplicate names" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "infinite": false, "nextlayerid": 4, "orientation": "orthogonal",
        \\  "tiledversion": "1.12.1", "version": "1.10",
        \\  "layers": [
        \\    {"id": 1, "name": "dup", "type": "tilelayer", "data": [1]},
        \\    {"id": 2, "name": "mid", "type": "tilelayer", "data": [2]},
        \\    {"id": 3, "name": "dup", "type": "tilelayer", "data": [3]}
        \\  ]
        \\}
    ;

    var map = try Map.initFromSlice(io, test_dir, allocator, json);
    defer map.deinit(allocator);

    try expectEqual(3, map.layers.len);
    try expectEqual(1, map.layers[0].id);
    try expectEqual(2, map.layers[1].id);
    try expectEqual(3, map.layers[2].id);
    try expectEqual(1, map.findLayer("dup").?.id);
}

test "findLayer searches nested group layers" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    var map = try Map.initFromSlice(io, test_dir, allocator, @embedFile("map.tmj"));
    defer map.deinit(allocator);

    const nested = map.findLayer("Nested Layer").?;
    try expectEqualStrings("Nested Layer", nested.name);
    try expectEqual(5, nested.id);
}

test "map exposes render_order, stagger/hex fields, parallax origin, and avoids pixelWidth u32 overflow" {
    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "height": 100000, "width": 100000, "tileheight": 100000, "tilewidth": 100000,
        \\  "orientation": "hexagonal",
        \\  "renderorder": "left-up",
        \\  "staggeraxis": "x",
        \\  "staggerindex": "even",
        \\  "hexsidelength": 12,
        \\  "parallaxoriginx": 3.5,
        \\  "parallaxoriginy": -2.5
        \\}
    ;

    var map = try Map.initFromSlice(std.testing.io, .cwd(), allocator, json);
    defer map.deinit(allocator);

    try expectEqual(Map.RenderOrder.@"left-up", map.render_order);
    try expectEqual(@as(?Map.StaggerAxis, .x), map.stagger_axis);
    try expectEqual(@as(?Map.StaggerIndex, .even), map.stagger_index);
    try expectEqual(@as(?u32, 12), map.hex_side_length);
    try expectEqual(@as(f32, 3.5), map.parallax_origin_x);
    try expectEqual(@as(f32, -2.5), map.parallax_origin_y);
    try expectEqual(@as(u64, 10_000_000_000), map.pixelWidth());
    try expectEqual(@as(u64, 10_000_000_000), map.pixelHeight());
}

test "out-of-order tilesets by firstgid resolve correctly in getTile" {
    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "tilesets": [
        \\    {"firstgid": 10, "image": "second.png", "columns": 1, "tilecount": 2, "tilewidth": 16, "tileheight": 16},
        \\    {"firstgid": 1, "image": "first.png", "columns": 1, "tilecount": 2, "tilewidth": 16, "tileheight": 16}
        \\  ]
        \\}
    ;

    var map = try Map.initFromSlice(std.testing.io, .cwd(), allocator, json);
    defer map.deinit(allocator);

    const first = map.getTile(2).?;
    try expectEqual(@as(u32, 1), first.first_gid);
    try expectEqualStrings("first.png", first.tileset.image.?);
    try expectEqual(@as(u32, 1), first.tile.id);

    const second = map.getTile(11).?;
    try expectEqual(@as(u32, 10), second.first_gid);
    try expectEqualStrings("second.png", second.tileset.image.?);
    try expectEqual(@as(u32, 1), second.tile.id);
}

test "Map.initFromSlice handles allocation failures cleanly" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const Check = struct {
        fn run(allocator: std.mem.Allocator, dir: std.Io.Dir, json: []const u8) !void {
            var map = try Map.initFromSlice(std.testing.io, dir, allocator, json);
            map.deinit(allocator);
        }
    };

    try std.testing.checkAllAllocationFailures(std.testing.allocator, Check.run, .{ test_dir, @embedFile("map.tmj") });
    try std.testing.checkAllAllocationFailures(std.testing.allocator, Check.run, .{ test_dir, @embedFile("map-base64-zlib.tmj") });
}

const tmz = @import("tmz");
const Map = tmz.Map;

const openTestDir = @import("tests.zig").openTestDir;

const std = @import("std");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
