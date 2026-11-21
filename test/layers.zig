test "object layer" {
    const allocator = std.testing.allocator;

    const json = @embedFile("object_layer.json");

    const parsed_layer = try std.json.parseFromSlice(std.json.Value, allocator, json, .{ .ignore_unknown_fields = true });
    defer parsed_layer.deinit();
    const managed_layer = try std.json.parseFromValue(Layer.JsonLayer, allocator, parsed_layer.value, .{ .ignore_unknown_fields = true });
    defer managed_layer.deinit();
    const json_layer = managed_layer.value;

    const properties = json_layer.properties.?;
    for (properties) |prop| {
        try std.testing.expectEqualStrings("custom", prop.name);
    }

    try expectEqual(Layer.JsonLayer.DrawOrder.topdown, json_layer.draw_order);

    var layer = try Layer.fromJson(std.testing.io, .cwd(), allocator, json_layer);
    defer layer.deinit(allocator);

    const object_group = &layer.content.object_group;

    try expectEqual(tmz.layer.ObjectGroup.DrawOrder.topdown, object_group.draw_order);
    try expectEqual(5, object_group.objects.len);

    const text_obj = object_group.objects[0];
    try expectEqual(.text, text_obj.type);
    try expectEqualStrings("Hello World", text_obj.text.?.text);
    const obj_prop = text_obj.properties.get("obj_prop").?;
    try expectEqualStrings("obj_value", obj_prop.value.string);

    const tile_obj = object_group.objects[1];
    try expectEqual(.tile, tile_obj.type);

    const ellipse_obj = object_group.objects[2];
    try expectEqual(.ellipse, ellipse_obj.type);

    const polygon_obj = object_group.objects[3];
    try expectEqual(.polygon, polygon_obj.type);
    try expectEqual(3, polygon_obj.polygon.?.len);

    const polyline_obj = object_group.objects[4];
    try expectEqual(.polyline, polyline_obj.type);
    try expectEqual(2, polyline_obj.polyline.?.len);

    const by_class = object_group.getByClass("hello").?;
    try expectEqual(1, by_class.id);

    const by_name = object_group.get("polygon").?;
    try expectEqual(8, by_name.id);

    try expectEqual(null, object_group.getByClass("nonexistent"));
    try expectEqual(null, object_group.get("nonexistent"));
}

test "image layer" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);

    const allocator = std.testing.allocator;
    const test_map = @embedFile("map.tmj");

    var map = try tmz.Map.initFromSlice(io, test_dir, allocator, test_map);
    defer map.deinit(allocator);

    const layer = map.findLayer("Image Layer 1").?;
    const image_layer = layer.content.image_layer;
    try expectEqualStrings("", image_layer.image);
    try expectEqual(false, image_layer.repeat_x);
    try expectEqual(false, image_layer.repeat_y);
    try expectEqual(null, image_layer.transparent_color);
}

test "Compression parses empty string as none and rejects invalid values" {
    const source: std.json.Value = .{ .string = "" };
    const compression = try Compression.jsonParseFromValue(std.testing.allocator, source, .{});
    try expectEqual(.none, compression);

    try std.testing.expectError(
        error.InvalidEnumTag,
        Compression.jsonParseFromValue(std.testing.allocator, .{ .string = "lz4" }, .{}),
    );
    try std.testing.expectError(
        error.UnexpectedToken,
        Compression.jsonParseFromValue(std.testing.allocator, .{ .integer = 1 }, .{}),
    );
}

test "Layer exposes transform, tint, parallax, and allows omitted image on imagelayer" {
    const allocator = std.testing.allocator;
    const json =
        \\{
        \\  "height": 2, "width": 2, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "bg", "type": "imagelayer",
        \\      "opacity": 0.5, "offsetx": 10.5, "offsety": -4.0,
        \\      "parallaxx": 0.25, "parallaxy": 0.75,
        \\      "tintcolor": "#80ff0000", "locked": true, "visible": false
        \\    },
        \\    {
        \\      "id": 2, "name": "tiles", "type": "tilelayer",
        \\      "width": 2, "height": 2, "startx": -16, "starty": -32,
        \\      "data": [1, 2, 3, 4]
        \\    }
        \\  ]
        \\}
    ;

    var map = try tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, json);
    defer map.deinit(allocator);

    const bg = map.findLayer("bg").?;
    try expectEqual(@as(f32, 0.5), bg.opacity);
    try expectEqual(@as(f32, 10.5), bg.offset_x);
    try expectEqual(@as(f32, -4.0), bg.offset_y);
    try expectEqual(@as(f32, 0.25), bg.parallax_x);
    try expectEqual(@as(f32, 0.75), bg.parallax_y);
    try expectEqual(tmz.Color{ .a = 0x80, .r = 0xff, .g = 0x00, .b = 0x00 }, bg.tint_color.?);
    try expectEqual(true, bg.locked);
    try expectEqual(false, bg.visible);
    try expectEqualStrings("", bg.content.image_layer.image);

    const tiles = map.findLayer("tiles").?;
    try expectEqual(@as(?i32, -16), tiles.start_x);
    try expectEqual(@as(?i32, -32), tiles.start_y);
    try expectEqual(@as(?u32, 2), tiles.content.tile_layer.width);
    try expectEqual(@as(?u32, 2), tiles.content.tile_layer.height);
}

test "tile layer rejects size mismatches, missing dimensions, and oversize compressed payloads" {
    const allocator = std.testing.allocator;

    // CSV size mismatch
    const bad_csv =
        \\{
        \\  "height": 2, "width": 2, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [{"id": 1, "name": "t", "type": "tilelayer", "width": 2, "height": 2, "data": [1, 2, 3]}]
        \\}
    ;
    try std.testing.expectError(error.DataSizeMismatch, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, bad_csv));

    // Base64 missing width/height
    const missing_dims =
        \\{
        \\  "height": 2, "width": 2, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [{"id": 1, "name": "t", "type": "tilelayer", "encoding": "base64", "data": "AQAAAA=="}]
        \\}
    ;
    try std.testing.expectError(error.MissingField, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, missing_dims));

    // Base64 uncompressed size mismatch (1 tile encoded, 2x2 expected)
    const bad_b64_size =
        \\{
        \\  "height": 2, "width": 2, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [{"id": 1, "name": "t", "type": "tilelayer", "encoding": "base64", "width": 2, "height": 2, "data": "AQAAAA=="}]
        \\}
    ;
    try std.testing.expectError(error.DataSizeMismatch, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, bad_b64_size));

    // Corrupt base64 (valid 4-byte decoded length, invalid characters)
    const bad_b64 =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [{"id": 1, "name": "t", "type": "tilelayer", "encoding": "base64", "width": 1, "height": 1, "data": "!!!!!!=="}]
        \\}
    ;
    try std.testing.expectError(error.InvalidCharacter, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, bad_b64));

    // Oversize compressed stream (zlib stream of 3600 bytes from map-base64-zlib.tmj declared as 1x1 = 4 bytes)
    const oversize_zlib =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "t", "type": "tilelayer",
        \\      "encoding": "base64", "compression": "zlib",
        \\      "width": 1, "height": 1,
        \\      "data": "eJztwQEBAAAAASD+nzZE1QAAAPBoHCAAAg=="
        \\    }
        \\  ]
        \\}
    ;
    try std.testing.expectError(error.DataSizeMismatch, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, oversize_zlib));

    // Corrupt compressed stream
    const corrupt_zlib =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "t", "type": "tilelayer",
        \\      "encoding": "base64", "compression": "zlib",
        \\      "width": 1, "height": 1,
        \\      "data": "AQAAAA=="
        \\    }
        \\  ]
        \\}
    ;
    try std.testing.expectError(error.ReadFailed, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, corrupt_zlib));

    // Chunk CSV size mismatch
    const bad_chunk_csv =
        \\{
        \\  "height": 2, "width": 2, "tileheight": 16, "tilewidth": 16,
        \\  "infinite": true, "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "t", "type": "tilelayer",
        \\      "chunks": [{"x": 0, "y": 0, "width": 2, "height": 2, "data": [1, 2]}]
        \\    }
        \\  ]
        \\}
    ;
    try std.testing.expectError(error.DataSizeMismatch, tmz.Map.initFromSlice(std.testing.io, .cwd(), allocator, bad_chunk_csv));
}

test "JsonLayer parses repeaty and rejects missing required fields" {
    const allocator = std.testing.allocator;

    const repeat_json =
        \\{"id": 1, "name": "bg", "type": "imagelayer", "image": "bg.png", "repeatx": true, "repeaty": true}
    ;
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, repeat_json, .{});
    defer parsed.deinit();
    const managed = try std.json.parseFromValue(Layer.JsonLayer, allocator, parsed.value, .{});
    defer managed.deinit();

    try expectEqual(true, managed.value.repeatx);
    try expectEqual(true, managed.value.repeaty);
    try expectEqual(1.0, managed.value.opacity);
    try expectEqual(true, managed.value.visible);

    const missing_id_json =
        \\{"name": "bad", "type": "tilelayer"}
    ;
    const bad_parsed = try std.json.parseFromSlice(std.json.Value, allocator, missing_id_json, .{});
    defer bad_parsed.deinit();
    try std.testing.expectError(
        error.MissingField,
        std.json.parseFromValue(Layer.JsonLayer, allocator, bad_parsed.value, .{}),
    );
}

test "JsonChunk rejects missing data" {
    const allocator = std.testing.allocator;
    const bad_chunk =
        \\{"x": 0, "y": 0, "width": 2, "height": 2}
    ;
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, bad_chunk, .{});
    defer parsed.deinit();
    try std.testing.expectError(
        error.MissingField,
        std.json.parseFromValue(tmz.layer.Chunk.JsonChunk, allocator, parsed.value, .{}),
    );
}

const tmz = @import("tmz");
const Layer = tmz.Layer;
const Compression = @import("tmz").layer.Compression;

const openTestDir = @import("tests.zig").openTestDir;

const std = @import("std");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
