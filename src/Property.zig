/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#property
name: []const u8,
property_type: ?[]const u8 = null,
type: Type = .string,
value: Value,

pub const Type = enum { string, int, float, bool, color, file, object, class };
pub const Value = union(Type) {
    string: []const u8,
    int: i64,
    float: f32,
    bool: bool,
    color: ?Color,
    file: []const u8,
    object: u32,
    class: std.StringHashMapUnmanaged(Property),
};

pub fn fromJson(allocator: Allocator, property: Property) Allocator.Error!Property {
    const name = try allocator.dupe(u8, property.name);
    errdefer allocator.free(name);

    const property_type = if (property.property_type) |pt| try allocator.dupe(u8, pt) else null;
    errdefer if (property_type) |pt| allocator.free(pt);

    const value: Value = switch (property.value) {
        .string => |s| .{ .string = try allocator.dupe(u8, s) },
        .file => |f| .{ .file = try allocator.dupe(u8, f) },
        .class => |members| blk: {
            var cloned: std.StringHashMapUnmanaged(Property) = .empty;
            errdefer {
                var it = cloned.valueIterator();
                while (it.next()) |p| p.deinit(allocator);
                cloned.deinit(allocator);
            }
            var it = members.valueIterator();
            while (it.next()) |member| {
                var duped = try Property.fromJson(allocator, member.*);
                errdefer duped.deinit(allocator);
                if (cloned.fetchRemove(duped.name)) |old| {
                    var old_prop = old.value;
                    old_prop.deinit(allocator);
                }
                try cloned.put(allocator, duped.name, duped);
            }
            break :blk .{ .class = cloned };
        },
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
        .class => |*members| {
            var it = members.valueIterator();
            while (it.next()) |p| p.deinit(allocator);
            members.deinit(allocator);
        },
        else => {},
    }
}

pub fn jsonParseFromValue(allocator: Allocator, source: std.json.Value, options: ParseOptions) std.json.ParseFromValueError!Property {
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
            .color => .{
                .color = if (value == .string and value.string.len == 0)
                    null
                else
                    try Color.jsonParseFromValue(allocator, value, options),
            },
            .class => .{ .class = try parseClassMembers(allocator, value, options) },
            inline else => |tag| @unionInit(Value, @tagName(tag), try innerParseFromValue(
                @FieldType(Value, @tagName(tag)),
                allocator,
                value,
                options,
            )),
        },
    };
}

fn parseClassMembers(
    allocator: Allocator,
    source: std.json.Value,
    options: ParseOptions,
) std.json.ParseFromValueError!std.StringHashMapUnmanaged(Property) {
    if (source != .object) return error.UnexpectedToken;
    var members: std.StringHashMapUnmanaged(Property) = .empty;
    var it = source.object.iterator();
    while (it.next()) |entry| {
        const key = try innerParseFromValue([]const u8, allocator, .{ .string = entry.key_ptr.* }, options);
        const member: Property = switch (entry.value_ptr.*) {
            .string => |s| .{
                .name = key,
                .type = .string,
                .value = .{ .string = try innerParseFromValue([]const u8, allocator, .{ .string = s }, options) },
            },
            .integer => |i| .{
                .name = key,
                .type = .int,
                .value = .{ .int = i },
            },
            .float => |f| .{
                .name = key,
                .type = .float,
                .value = .{ .float = @floatCast(f) },
            },
            .bool => |b| .{
                .name = key,
                .type = .bool,
                .value = .{ .bool = b },
            },
            .number_string => |s| if (std.fmt.parseInt(i64, s, 10)) |i| .{
                .name = key,
                .type = .int,
                .value = .{ .int = i },
            } else |_| if (std.fmt.parseFloat(f32, s)) |f| .{
                .name = key,
                .type = .float,
                .value = .{ .float = f },
            } else |_| return error.InvalidNumber,
            .object => .{
                .name = key,
                .type = .class,
                .value = .{ .class = try parseClassMembers(allocator, entry.value_ptr.*, options) },
            },
            .null, .array => return error.UnexpectedToken,
        };
        try members.put(allocator, member.name, member);
    }
    return members;
}

const Property = @This();

const std = @import("std");
const ParseOptions = std.json.ParseOptions;
const innerParseFromValue = std.json.innerParseFromValue;
const Allocator = std.mem.Allocator;

const tmz = @import("root.zig");
const Color = tmz.Color;
