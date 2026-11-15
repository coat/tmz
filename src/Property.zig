/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#property
name: []const u8,
property_type: ?[]const u8 = null,
type: Type = .string,
value: Value,

pub const Type = enum { string, int, float, bool, color, file };
pub const Value = union(enum) {
    string: []const u8,
    int: i64,
    float: f32,
    bool: bool,
    color: Color,
    file: []const u8,
};

pub fn fromJson(allocator: Allocator, property: Property) !Property {
    const name = try allocator.dupe(u8, property.name);
    errdefer allocator.free(name);

    const property_type = if (property.property_type) |pt| try allocator.dupe(u8, pt) else null;
    errdefer if (property_type) |pt| allocator.free(pt);

    const value: Value = switch (property.value) {
        .string => .{ .string = try allocator.dupe(u8, property.value.string) },
        .file => .{ .file = try allocator.dupe(u8, property.value.file) },
        else => property.value,
    };

    return .{
        .name = name,
        .property_type = property_type,
        .type = property.type,
        .value = value,
    };
}

pub fn deinit(self: *Property, allocator: Allocator) void {
    allocator.free(self.name);
    if (self.property_type) |pt| allocator.free(pt);
    switch (self.value) {
        .string => |s| allocator.free(s),
        .file => |f| allocator.free(f),
        else => {},
    }
}

pub fn jsonParseFromValue(allocator: Allocator, source: std.json.Value, options: ParseOptions) !Property {
    if (source != .object) return error.UnexpectedToken;
    const obj = source.object;

    const property_type: Type = if (obj.get("type")) |t|
        try innerParseFromValue(Type, allocator, t, options)
    else
        .string;

    const name_val = obj.get("name") orelse return error.MissingField;
    const value = obj.get("value") orelse return error.MissingField;
    return .{
        .name = try innerParseFromValue([]const u8, allocator, name_val, options),
        .property_type = if (obj.get("propertytype")) |s| try innerParseFromValue([]const u8, allocator, s, options) else null,

        .type = property_type,

        .value = switch (property_type) {
            inline else => |tag| @unionInit(Value, @tagName(tag), try innerParseFromValue(
                @typeInfo(Value).@"union".field_types[@backingInt(tag)],
                allocator,
                value,
                options,
            )),
        },
    };
}

const Property = @This();

const std = @import("std");
const ParseOptions = std.json.ParseOptions;
const innerParseFromValue = std.json.innerParseFromValue;
const Allocator = std.mem.Allocator;

const tmz = @import("root.zig");
const Color = tmz.Color;
