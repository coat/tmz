test "initFromSlice" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const test_tileset = @embedFile("tileset.tsj");

    const allocator = std.testing.allocator;

    var tileset = try Tileset.initFromSlice(io, test_dir, allocator, test_tileset);
    defer tileset.deinit(allocator);

    try tilesetTests(tileset);
}

test "initFromFile" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;

    var tileset = try Tileset.initFromFile(io, test_dir, allocator, "tileset.tsj");
    defer tileset.deinit(allocator);

    try tilesetTests(tileset);
}

fn tilesetTests(tileset: Tileset) !void {
    try expectEqual(4, tileset.tile_count);
    try expectEqual(16, tileset.tile_width);
    try expectEqual(16, tileset.tile_height);
    try expectEqual(4, tileset.tiles.size);
    try expectEqualStrings("tilemap.png", tileset.image.?);

    const tile_0 = tileset.tiles.get(0).?;
    try expectEqual(0, tile_0.id);
    try expectEqual(null, tile_0.animation);
    try expectEqual(0, tile_0.x);
    try expectEqual(0, tile_0.y);
    try expectEqual(tileset.tile_width, 16);

    const tile_1 = tileset.tiles.get(1).?;
    try expectEqual(1, tile_1.id);
    try expectEqual(1 * tileset.tile_width, tile_1.x);
    try expectEqual(0, tile_1.y);

    const tile_2 = tileset.tiles.get(2).?;
    try expectEqual(2, tile_2.id);
    try expectEqual(0, tile_2.x);
    try expectEqual(1 * tileset.tile_height, tile_2.y);

    const tile_3 = tileset.tiles.get(3).?;
    try expectEqual(3, tile_3.id);
    try expectEqual(1 * tileset.tile_width, tile_3.x);
    try expectEqual(1 * tileset.tile_height, tile_3.y);
    try expectEqual(4, tile_3.animation.?.len);

    const properties = tileset.properties;
    try expectEqual(1, properties.size);

    const prop = properties.get("custom").?;
    try expectEqualStrings("custom", prop.name);
    try expectEqual(.int, prop.type);
    try expectEqual(50, prop.value.int);
}

test "image collection tileset with columns == 0 preserves tile dimensions" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    var tileset = try Tileset.initFromFile(io, test_dir, allocator, "images_tileset.tsj");
    defer tileset.deinit(allocator);

    try expectEqual(0, tileset.columns);
    try expectEqual(1, tileset.tiles.size);
    try expectEqualStrings("test", tileset.name);
    const tile = tileset.tiles.get(0).?;
    try expectEqual(0, tile.x);
    try expectEqual(0, tile.y);
    try expectEqual(16, tile.width);
    try expectEqual(16, tile.height);
    try expectEqualStrings("tile.png", tile.image.?);
    try expectEqual(@as(?u32, 16), tile.image_width);
    try expectEqual(@as(?u32, 16), tile.image_height);
}

test "tileset preserves sub-rect coordinates, tile metadata, collision objects, and tileset fields" {
    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "name": "dungeon",
        \\  "class": "env",
        \\  "columns": 2,
        \\  "tilecount": 2,
        \\  "tilewidth": 16,
        \\  "tileheight": 16,
        \\  "margin": 1,
        \\  "spacing": 2,
        \\  "image": "dungeon.png",
        \\  "imagewidth": 64,
        \\  "imageheight": 32,
        \\  "transparentcolor": "#ff00ff",
        \\  "tiles": [
        \\    {
        \\      "id": 0,
        \\      "x": 5,
        \\      "y": 7,
        \\      "width": 12,
        \\      "height": 10,
        \\      "class": "wall",
        \\      "animation": [{"duration": 120, "tileid": 1}],
        \\      "properties": [{"name": "solid", "type": "bool", "value": true}],
        \\      "objectgroup": {
        \\        "draworder": "index",
        \\        "objects": [
        \\          {"id": 1, "name": "hitbox", "x": 0, "y": 0, "width": 16, "height": 16}
        \\        ]
        \\      }
        \\    }
        \\  ]
        \\}
    ;

    var tileset = try Tileset.initFromSlice(std.testing.io, .cwd(), allocator, json);
    defer tileset.deinit(allocator);

    try expectEqualStrings("dungeon", tileset.name);
    try expectEqualStrings("env", tileset.class.?);
    try expectEqual(@as(u32, 1), tileset.margin);
    try expectEqual(@as(u32, 2), tileset.spacing);
    try expectEqual(@as(?u32, 64), tileset.image_width);
    try expectEqual(@as(?u32, 32), tileset.image_height);
    try expectEqual(tmz.Color{ .a = 0xff, .r = 0xff, .g = 0x00, .b = 0xff }, tileset.transparent_color.?);

    const tile0 = tileset.tiles.get(0).?;
    // Explicit sub-rect x/y are preserved rather than clobbered by grid coordinates.
    try expectEqual(@as(u32, 5), tile0.x);
    try expectEqual(@as(u32, 7), tile0.y);
    try expectEqual(@as(u32, 12), tile0.width);
    try expectEqual(@as(u32, 10), tile0.height);
    try expectEqualStrings("wall", tile0.class.?);
    try expectEqual(@as(u32, 120), tile0.animation.?[0].duration);
    try expectEqual(@as(u32, 1), tile0.animation.?[0].tile_id);
    try expectEqual(true, tile0.properties.get("solid").?.value.bool);
    try expectEqual(.index, tile0.object_group.?.draw_order);
    try expectEqualStrings("hitbox", tile0.object_group.?.objects[0].name);

    const tile1 = tileset.tiles.get(1).?;
    // Grid coordinate: margin (1) + 1 * (16 + 2) = 19
    try expectEqual(@as(u32, 19), tile1.x);
    try expectEqual(@as(u32, 1), tile1.y);
}

test "cyclic external tileset source returns SourceRecursionLimit" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(io, .{ .sub_path = "a.tsj", .data = "{\"source\": \"b.tsj\"}" });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.tsj", .data = "{\"source\": \"a.tsj\"}" });

    try std.testing.expectError(
        error.SourceRecursionLimit,
        Tileset.initFromFile(io, tmp.dir, allocator, "a.tsj"),
    );
}

test "tileset grid arithmetic overflow returns Overflow" {
    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "columns": 2,
        \\  "tilecount": 2,
        \\  "tilewidth": 4000000000,
        \\  "tileheight": 16,
        \\  "spacing": 400000000
        \\}
    ;
    try std.testing.expectError(
        error.Overflow,
        Tileset.initFromSlice(std.testing.io, .cwd(), allocator, json),
    );
}

test "Tileset.initFromSlice handles allocation failures cleanly" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const test_tileset = @embedFile("tileset.tsj");
    const Check = struct {
        fn run(allocator: std.mem.Allocator, dir: std.Io.Dir, json: []const u8) !void {
            var ts = try Tileset.initFromSlice(std.testing.io, dir, allocator, json);
            ts.deinit(allocator);
        }
    };
    try std.testing.checkAllAllocationFailures(std.testing.allocator, Check.run, .{ test_dir, test_tileset });
}

test "initFromFile resolves tileset relative to directory" {
    const allocator = std.testing.allocator;
    var tileset = try Tileset.initFromFile(std.testing.io, .cwd(), allocator, "test/tileset.tsj");
    defer tileset.deinit(allocator);

    try tilesetTests(tileset);
}

const tmz = @import("tmz");
const Tileset = tmz.Tileset;

const openTestDir = @import("tests.zig").openTestDir;

const std = @import("std");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
