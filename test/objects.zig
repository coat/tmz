test "object template: instance overrides template fields and properties" {
    const io = std.testing.io;
    var test_dir = try openTestDir();
    defer test_dir.close(io);
    const allocator = std.testing.allocator;

    var map = try Map.initFromFile(io, test_dir, allocator, "map_template_override.tmj");
    defer map.deinit(allocator);

    const obj = map.findObject("override_test").?;

    // width: instance 150 overrides template 200
    try expectEqual(150.0, obj.width);
    // height: not in instance, inherited from template (50)
    try expectEqual(50.0, obj.height);
    // rotation: not in instance, inherited from template (45.0)
    try expectEqual(45.0, obj.rotation);
    // visible: instance true overrides template false
    try expectEqual(true, obj.visible);
    // name: instance overrides template "base"
    try expectEqualStrings("override_test", obj.name);
    try expectEqual(.rectangle, obj.type);

    // shared_key: instance "from_instance" wins over template "from_template"
    const shared = obj.properties.get("shared_key").?;
    try expectEqual(.string, shared.type);
    try expectEqualStrings("from_instance", shared.value.string);

    // template_only: flows through from template (no instance override)
    const tmpl_only = obj.properties.get("template_only").?;
    try expectEqual(.int, tmpl_only.type);
    try expectEqual(99, tmpl_only.value.int);

    try expectEqual(2, obj.properties.size);
}

test "point object and omitted optional fields" {
    const allocator = std.testing.allocator;
    const json =
        \\{"id": 7, "point": true, "x": 12.5, "y": 24.0}
    ;
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json, .{});
    defer parsed.deinit();
    const managed = try std.json.parseFromValue(tmz.Object.JsonObject, allocator, parsed.value, .{});
    defer managed.deinit();

    var obj = try tmz.Object.fromJson(std.testing.io, .cwd(), allocator, managed.value);
    defer obj.deinit(allocator);

    try expectEqual(.point, obj.type);
    try expectEqual(7, obj.id);
    try expectEqualStrings("", obj.name);
    try expectEqual(0.0, obj.width);
    try expectEqual(0.0, obj.height);
    try expectEqual(0.0, obj.rotation);
    try expectEqual(true, obj.visible);
    try expectEqual(12.5, obj.x);
    try expectEqual(24.0, obj.y);
}

test "object with ellipse: false is treated as rectangle" {
    const allocator = std.testing.allocator;
    const json =
        \\{"id": 8, "ellipse": false}
    ;
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json, .{});
    defer parsed.deinit();
    const managed = try std.json.parseFromValue(tmz.Object.JsonObject, allocator, parsed.value, .{});
    defer managed.deinit();

    var obj = try tmz.Object.fromJson(std.testing.io, .cwd(), allocator, managed.value);
    defer obj.deinit(allocator);

    try expectEqual(.rectangle, obj.type);
}

test "object template inherits string, polygon, and text fields without UAF" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(io, .{
        .sub_path = "sign.tj",
        .data =
        \\{
        \\  "type": "template",
        \\  "object": {
        \\    "name": "inherited_sign",
        \\    "type": "signpost",
        \\    "width": 64,
        \\    "height": 32,
        \\    "text": {
        \\      "text": "Beware of dragons",
        \\      "bold": true,
        \\      "color": "#ff336699",
        \\      "fontfamily": "monospace",
        \\      "pixelsize": 20,
        \\      "halign": "center",
        \\      "valign": "bottom"
        \\    }
        \\  }
        \\}
        ,
    });

    try tmp.dir.writeFile(io, .{
        .sub_path = "poly.tj",
        .data =
        \\{
        \\  "type": "template",
        \\  "object": {
        \\    "name": "inherited_poly",
        \\    "class": "hazard",
        \\    "polygon": [{"x": 0, "y": 0}, {"x": 10, "y": 0}, {"x": 5, "y": 10}]
        \\  }
        \\}
        ,
    });

    const map_json =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "objs", "type": "objectgroup",
        \\      "objects": [
        \\        {"id": 1, "template": "sign.tj", "x": 10, "y": 20},
        \\        {"id": 2, "template": "poly.tj", "x": 30, "y": 40}
        \\      ]
        \\    }
        \\  ]
        \\}
    ;

    var map = try Map.initFromSlice(io, tmp.dir, allocator, map_json);
    defer map.deinit(allocator);

    const sign = map.findObject("inherited_sign").?;
    try expectEqualStrings("inherited_sign", sign.name);
    try expectEqualStrings("signpost", sign.class.?);
    try expectEqual(.text, sign.type);
    const t = sign.text.?;
    try expectEqualStrings("Beware of dragons", t.text);
    try expectEqual(true, t.bold);
    try expectEqual(tmz.Color{ .a = 0xff, .r = 0x33, .g = 0x66, .b = 0x99 }, t.color.?);
    try expectEqualStrings("monospace", t.font_family);
    try expectEqual(@as(u32, 20), t.pixel_size);
    try expectEqual(tmz.Text.HAlign.center, t.halign);
    try expectEqual(tmz.Text.VAlign.bottom, t.valign);

    const poly = map.findObject("inherited_poly").?;
    try expectEqualStrings("inherited_poly", poly.name);
    try expectEqualStrings("hazard", poly.class.?);
    try expectEqual(.polygon, poly.type);
    try expectEqual(@as(usize, 3), poly.polygon.?.len);
    try expectEqual(@as(f32, 10), poly.polygon.?[1].x);
}

test "tile object template loads template-local tileset relative to template directory" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDirPath(io, "templates/tilesets");
    try tmp.dir.writeFile(io, .{
        .sub_path = "templates/tilesets/coin.tsj",
        .data =
        \\{
        \\  "name": "coin_sheet",
        \\  "columns": 2, "tilecount": 2,
        \\  "tilewidth": 16, "tileheight": 16,
        \\  "image": "coin.png"
        \\}
        ,
    });
    try tmp.dir.writeFile(io, .{
        .sub_path = "templates/coin.tj",
        .data =
        \\{
        \\  "type": "template",
        \\  "tileset": {"firstgid": 1, "source": "tilesets/coin.tsj"},
        \\  "object": {"name": "coin", "gid": 2, "width": 16, "height": 16}
        \\}
        ,
    });

    const map_json =
        \\{
        \\  "height": 1, "width": 1, "tileheight": 16, "tilewidth": 16,
        \\  "orientation": "orthogonal",
        \\  "layers": [
        \\    {
        \\      "id": 1, "name": "objs", "type": "objectgroup",
        \\      "objects": [{"id": 1, "template": "templates/coin.tj", "x": 8, "y": 8}]
        \\    }
        \\  ]
        \\}
    ;

    var map = try Map.initFromSlice(io, tmp.dir, allocator, map_json);
    defer map.deinit(allocator);

    const coin = map.findObject("coin").?;
    try expectEqual(.tile, coin.type);
    try expectEqual(@as(?u32, 2), coin.gid);
    const ts_ref = coin.template_tileset.?;
    try expectEqual(@as(u32, 1), ts_ref.first_gid);
    try expectEqualStrings("tilesets/coin.tsj", ts_ref.source.?);
    try expectEqualStrings("coin_sheet", ts_ref.tileset.name);
    try expectEqualStrings("coin.png", ts_ref.tileset.image.?);
    try expectEqual(@as(u32, 16), ts_ref.tileset.tiles.get(1).?.x);
}

const tmz = @import("tmz");
const Map = tmz.Map;
const openTestDir = @import("tests.zig").openTestDir;
const std = @import("std");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
