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

const tmz = @import("tmz");
const Map = tmz.Map;
const openTestDir = @import("tests.zig").openTestDir;
const std = @import("std");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
