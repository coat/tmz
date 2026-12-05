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
    try expectEqual(4, tileset.tilecount);
    try expectEqual(16, tileset.tile_width);
    try expectEqual(16, tileset.tile_height);
    try expectEqual(4, tileset.tiles.size);
    try expectEqual(1, tileset.first_gid);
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
    const tile = tileset.tiles.get(0).?;
    try expectEqual(0, tile.x);
    try expectEqual(0, tile.y);
    try expectEqual(16, tile.width);
    try expectEqual(16, tile.height);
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
