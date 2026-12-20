/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#object
pub const Object = struct {
    gid: ?u32 = null,
    height: f32,
    id: u32,
    name: []const u8,
    point: ?bool = null,
    polygon: ?[]Point = null,
    polyline: ?[]Point = null,
    properties: std.StringHashMapUnmanaged(Property),
    rotation: f32,
    template: ?[]const u8 = null,
    template_tileset: ?*tmz.Map.TilesetRef = null,
    text: ?Text = null,
    class: ?[]const u8 = null,
    visible: bool,
    width: f32,
    x: f32,
    y: f32,

    type: Type,

    pub const Type = enum {
        rectangle,
        ellipse,
        point,
        polygon,
        polyline,
        tile,
        text,
    };

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_obj: JsonObject) tmz.Layer.LoadError!Object {
        var properties: std.StringHashMapUnmanaged(Property) = .empty;
        errdefer {
            var it = properties.valueIterator();
            while (it.next()) |prop| prop.deinit(allocator);
            properties.deinit(allocator);
        }

        // Kept at function scope so slices borrowed from the template JSON
        // via `applyTemplate` remain valid until duped into `allocator` below.
        var template_arena = std.heap.ArenaAllocator.init(allocator);
        defer template_arena.deinit();

        var template_tileset: ?*tmz.Map.TilesetRef = null;
        errdefer if (template_tileset) |ts| {
            ts.deinit(allocator);
            allocator.destroy(ts);
        };

        var json_object = json_obj;

        if (json_object.template) |template| {
            const arena_allocator = template_arena.allocator();

            const json = try tmz.readFileAlloc(io, dir, template, arena_allocator);

            const parsed_value = try std.json.parseFromSliceLeaky(std.json.Value, arena_allocator, json, .{ .ignore_unknown_fields = true });
            const json_template = try std.json.parseFromValueLeaky(JsonObject.Template, arena_allocator, parsed_value, .{ .ignore_unknown_fields = true });

            if (json_template.tileset) |json_tileset| {
                const ts = try allocator.create(tmz.Map.TilesetRef);
                errdefer allocator.destroy(ts);

                const ts_source = if (json_tileset.source) |s| try allocator.dupe(u8, s) else null;
                errdefer if (ts_source) |s| allocator.free(s);

                const loaded_tileset = if (Io.Dir.path.dirname(template)) |dirname| blk: {
                    var template_dir = try dir.openDir(io, dirname, .{});
                    defer template_dir.close(io);
                    break :blk try tmz.Tileset.fromJson(io, template_dir, allocator, json_tileset);
                } else try tmz.Tileset.fromJson(io, dir, allocator, json_tileset);

                ts.* = .{
                    .first_gid = json_tileset.firstgid orelse 1,
                    .source = ts_source,
                    .tileset = loaded_tileset,
                };
                template_tileset = ts;
            }

            const json_template_object = json_template.object;

            if (json_template_object.properties) |props| {
                for (props) |property| {
                    var prop = try Property.fromJson(allocator, property);
                    errdefer prop.deinit(allocator);
                    if (properties.fetchRemove(prop.name)) |old| {
                        var old_prop = old.value;
                        old_prop.deinit(allocator);
                    }
                    try properties.put(allocator, prop.name, prop);
                }
            }
            json_object.applyTemplate(json_template_object);
        }

        if (json_object.properties) |props| {
            for (props) |property| {
                var prop = try Property.fromJson(allocator, property);
                errdefer prop.deinit(allocator);
                if (properties.fetchRemove(prop.name)) |entry| {
                    var old = entry.value;
                    old.deinit(allocator);
                }
                try properties.put(allocator, prop.name, prop);
            }
        }

        const name = try allocator.dupe(u8, json_object.name orelse "");
        errdefer allocator.free(name);

        const class = if (json_object.class orelse json_object.type) |c| try allocator.dupe(u8, c) else null;
        errdefer if (class) |c| allocator.free(c);

        const template_path = if (json_object.template) |t| try allocator.dupe(u8, t) else null;
        errdefer if (template_path) |t| allocator.free(t);

        const polygon = if (json_object.polygon) |pts| try allocator.dupe(Point, pts) else null;
        errdefer if (polygon) |pts| allocator.free(pts);

        const polyline = if (json_object.polyline) |pts| try allocator.dupe(Point, pts) else null;
        errdefer if (polyline) |pts| allocator.free(pts);

        var text = if (json_object.text) |t| try Text.dupe(allocator, t) else null;
        errdefer if (text) |*t| t.deinit(allocator);

        const object: Object = .{
            .gid = json_object.gid,
            .height = json_object.height orelse 0,
            .id = json_object.id orelse return error.MissingField,
            .name = name,
            .point = json_object.point,
            .polygon = polygon,
            .polyline = polyline,
            .template = template_path,
            .template_tileset = template_tileset,
            .text = text,
            .class = class,
            .rotation = json_object.rotation orelse 0,
            .visible = json_object.visible orelse true,
            .width = json_object.width orelse 0,
            .x = json_object.x orelse 0,
            .y = json_object.y orelse 0,
            .properties = properties,

            .type = set_type: {
                if (json_object.gid != null) break :set_type .tile;
                if (json_object.point orelse false) break :set_type .point;
                if (json_object.ellipse orelse false) break :set_type .ellipse;
                if (json_object.polygon != null) break :set_type .polygon;
                if (json_object.polyline != null) break :set_type .polyline;
                if (json_object.text != null) break :set_type .text;
                break :set_type .rectangle;
            },
        };

        return object;
    }

    pub fn deinit(self: *Object, allocator: Allocator) void {
        allocator.free(self.name);
        if (self.class) |class| allocator.free(class);
        if (self.template) |t| allocator.free(t);
        if (self.template_tileset) |ts| {
            ts.deinit(allocator);
            allocator.destroy(ts);
        }
        if (self.polygon) |pts| allocator.free(pts);
        if (self.polyline) |pts| allocator.free(pts);
        if (self.text) |*t| t.deinit(allocator);

        var properties_it = self.properties.valueIterator();
        while (properties_it.next()) |value_ptr| {
            value_ptr.*.deinit(allocator);
        }
        self.properties.deinit(allocator);
    }

    pub const JsonObject = struct {
        pub const Template = struct {
            object: JsonObject,
            tileset: ?tmz.Tileset.JsonTileset = null,
            type: ?[]const u8 = null,
        };

        class: ?[]const u8 = null,
        ellipse: ?bool = null,
        gid: ?u32 = null,
        height: ?f32 = null,
        id: ?u32 = null,
        name: ?[]const u8 = null,
        opacity: ?f32 = null,
        point: ?bool = null,
        polygon: ?[]Point = null,
        polyline: ?[]Point = null,
        properties: ?[]Property = null,
        rotation: ?f32 = null,
        template: ?[]const u8 = null,
        text: ?Text = null,
        type: ?[]const u8 = null,
        visible: ?bool = null,
        width: ?f32 = null,
        x: ?f32 = null,
        y: ?f32 = null,

        pub fn applyTemplate(self: *JsonObject, template: JsonObject) void {
            self.class = self.class orelse template.class;
            self.ellipse = self.ellipse orelse template.ellipse;
            self.id = self.id orelse template.id;
            self.gid = self.gid orelse template.gid;
            self.height = self.height orelse template.height;
            self.name = self.name orelse template.name;
            self.opacity = self.opacity orelse template.opacity;
            self.point = self.point orelse template.point;
            self.polygon = self.polygon orelse template.polygon;
            self.polyline = self.polyline orelse template.polyline;
            self.rotation = self.rotation orelse template.rotation;
            self.text = self.text orelse template.text;
            self.type = self.type orelse template.type;
            self.visible = self.visible orelse template.visible;
            self.width = self.width orelse template.width;
        }
    };
};

/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#point
pub const Point = struct {
    x: f32,
    y: f32,
};

/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#text
pub const Text = struct {
    bold: bool = false,
    color: ?Color = null,
    font_family: []const u8 = "sans-serif",
    halign: HAlign = .left,
    italic: bool = false,
    kerning: bool = true,
    pixel_size: u32 = 16,
    strikeout: bool = false,
    text: []const u8,
    underline: bool = false,
    valign: VAlign = .top,
    wrap: bool = false,

    pub const HAlign = enum { center, right, justify, left };
    pub const VAlign = enum { center, bottom, top };

    pub fn jsonParseFromValue(allocator: Allocator, source: std.json.Value, options: std.json.ParseOptions) std.json.ParseFromValueError!Text {
        if (source != .object) return error.UnexpectedToken;
        const obj = source.object;

        const color: ?Color = if (obj.get("color")) |c| blk: {
            if (c == .string and c.string.len == 0) break :blk null;
            break :blk try Color.jsonParseFromValue(allocator, c, options);
        } else null;

        return .{
            .bold = if (obj.get("bold")) |v| try innerParseFromValue(bool, allocator, v, options) else false,
            .color = color,
            .font_family = if (obj.get("fontfamily")) |v| try innerParseFromValue([]const u8, allocator, v, options) else "sans-serif",
            .halign = if (obj.get("halign")) |v| try innerParseFromValue(HAlign, allocator, v, options) else .left,
            .italic = if (obj.get("italic")) |v| try innerParseFromValue(bool, allocator, v, options) else false,
            .kerning = if (obj.get("kerning")) |v| try innerParseFromValue(bool, allocator, v, options) else true,
            .pixel_size = if (obj.get("pixelsize")) |v| try innerParseFromValue(u32, allocator, v, options) else 16,
            .strikeout = if (obj.get("strikeout")) |v| try innerParseFromValue(bool, allocator, v, options) else false,
            .text = if (obj.get("text")) |v| try innerParseFromValue([]const u8, allocator, v, options) else "",
            .underline = if (obj.get("underline")) |v| try innerParseFromValue(bool, allocator, v, options) else false,
            .valign = if (obj.get("valign")) |v| try innerParseFromValue(VAlign, allocator, v, options) else .top,
            .wrap = if (obj.get("wrap")) |v| try innerParseFromValue(bool, allocator, v, options) else false,
        };
    }

    pub fn dupe(allocator: Allocator, src: Text) !Text {
        const font_family = try allocator.dupe(u8, src.font_family);
        errdefer allocator.free(font_family);

        const text = try allocator.dupe(u8, src.text);

        return .{
            .bold = src.bold,
            .color = src.color,
            .font_family = font_family,
            .halign = src.halign,
            .italic = src.italic,
            .kerning = src.kerning,
            .pixel_size = src.pixel_size,
            .strikeout = src.strikeout,
            .text = text,
            .underline = src.underline,
            .valign = src.valign,
            .wrap = src.wrap,
        };
    }

    pub fn deinit(self: *Text, allocator: Allocator) void {
        allocator.free(self.font_family);
        allocator.free(self.text);
    }
};

const tmz = @import("root.zig");
const Color = tmz.Color;
const Property = tmz.Property;

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const innerParseFromValue = std.json.innerParseFromValue;
