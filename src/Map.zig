height: u32,
width: u32,
tile_width: u32,
tile_height: u32,
infinite: bool,
orientation: Orientation,
render_order: RenderOrder = .@"right-down",
stagger_axis: ?StaggerAxis = null,
stagger_index: ?StaggerIndex = null,
hex_side_length: ?u32 = null,
parallax_origin_x: f32 = 0,
parallax_origin_y: f32 = 0,

layers: []Layer,
properties: std.StringHashMapUnmanaged(Property),
tilesets: []TilesetRef,

background_color: ?Color = null,
class: ?[]const u8,

pub const Orientation = enum { orthogonal, isometric, staggered, hexagonal };
pub const RenderOrder = enum { @"right-down", @"right-up", @"left-down", @"left-up" };
pub const StaggerAxis = enum { x, y };
pub const StaggerIndex = enum { odd, even };

/// Associates a map-local `first_gid` with a tileset so tilesets themselves
/// stay independent of any single map and can be shared later.
pub const TilesetRef = struct {
    first_gid: u32,
    source: ?[]const u8 = null,
    tileset: Tileset,

    pub fn deinit(self: *TilesetRef, allocator: Allocator) void {
        if (self.source) |s| allocator.free(s);
        self.tileset.deinit(allocator);
    }

    fn lessThan(_: void, a: TilesetRef, b: TilesetRef) bool {
        return a.first_gid < b.first_gid;
    }
};

pub fn initFromSlice(io: Io, dir: Io.Dir, alloc: Allocator, json: []const u8) !Map {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const arena_allocator = arena.allocator();

    const parsed_value = try std.json.parseFromSliceLeaky(std.json.Value, arena_allocator, json, .{ .ignore_unknown_fields = true });

    const json_map = try std.json.parseFromValueLeaky(JsonMap, arena_allocator, parsed_value, .{ .ignore_unknown_fields = true });

    var map: Map = .{
        .height = json_map.height,
        .width = json_map.width,
        .tile_width = json_map.tilewidth,
        .tile_height = json_map.tileheight,
        .infinite = json_map.infinite,
        .orientation = json_map.orientation,
        .render_order = json_map.renderorder orelse .@"right-down",
        .stagger_axis = json_map.staggeraxis,
        .stagger_index = json_map.staggerindex,
        .hex_side_length = json_map.hexsidelength,
        .parallax_origin_x = json_map.parallaxoriginx orelse 0,
        .parallax_origin_y = json_map.parallaxoriginy orelse 0,

        .background_color = json_map.backgroundcolor,
        .class = if (json_map.class) |c| try alloc.dupe(u8, c) else null,
        .tilesets = &.{},
        .layers = &.{},
        .properties = .empty,
    };
    errdefer map.deinit(alloc);

    if (json_map.tilesets) |json_tilesets| {
        const tilesets = try alloc.alloc(TilesetRef, json_tilesets.len);
        var initialized: usize = 0;
        errdefer {
            for (tilesets[0..initialized]) |*ref| ref.deinit(alloc);
            alloc.free(tilesets);
        }
        for (json_tilesets, 0..) |json_tileset, i| {
            const source = if (json_tileset.source) |s| try alloc.dupe(u8, s) else null;
            errdefer if (source) |s| alloc.free(s);

            tilesets[i] = .{
                .first_gid = json_tileset.firstgid orelse 1,
                .source = source,
                .tileset = try Tileset.fromJson(io, dir, alloc, json_tileset),
            };
            initialized += 1;
        }
        std.mem.sort(TilesetRef, tilesets, {}, TilesetRef.lessThan);
        map.tilesets = tilesets;
    }

    if (json_map.layers) |json_layers| {
        const layers = try alloc.alloc(Layer, json_layers.len);
        var initialized: usize = 0;
        errdefer {
            for (layers[0..initialized]) |*layer| layer.deinit(alloc);
            alloc.free(layers);
        }
        for (json_layers, 0..) |json_layer, i| {
            layers[i] = try Layer.fromJson(io, dir, alloc, json_layer);
            initialized += 1;
        }
        map.layers = layers;
    }

    if (json_map.properties) |properties| {
        for (properties) |property| {
            var prop = try Property.fromJson(alloc, property);
            errdefer prop.deinit(alloc);
            if (map.properties.fetchRemove(prop.name)) |old| {
                var old_prop = old.value;
                old_prop.deinit(alloc);
            }
            try map.properties.put(alloc, prop.name, prop);
        }
    }

    return map;
}

/// Loads a `.tmj` map from `path` inside `dir`, resolving external tilesets
/// and object templates relative to the map file's directory.
pub fn initFromFile(io: Io, dir: Io.Dir, allocator: Allocator, path: []const u8) !Map {
    const json = try tmz.readFileAlloc(io, dir, path, allocator);
    defer allocator.free(json);

    if (Io.Dir.path.dirname(path)) |dirname| {
        var base_dir = try dir.openDir(io, dirname, .{});
        defer base_dir.close(io);
        return initFromSlice(io, base_dir, allocator, json);
    }

    return initFromSlice(io, dir, allocator, json);
}

pub fn deinit(self: *Map, allocator: Allocator) void {
    if (self.class) |class| allocator.free(class);

    for (self.layers) |*layer| {
        layer.deinit(allocator);
    }
    if (self.layers.len > 0) allocator.free(self.layers);

    for (self.tilesets) |*ref| {
        ref.deinit(allocator);
    }
    if (self.tilesets.len > 0) allocator.free(self.tilesets);

    var properties_it = self.properties.valueIterator();
    while (properties_it.next()) |prop| {
        prop.*.deinit(allocator);
    }
    self.properties.deinit(allocator);
}

pub const TileResult = struct {
    tile: *const Tile,
    tileset: *const Tileset,
    first_gid: u32,
    flags: Flags,
};

pub fn getTile(self: *const Map, gid: u32) ?TileResult {
    const decoded = Gid.fromInt(gid);
    const raw_gid: u32 = decoded.gid;
    if (raw_gid == 0) return null;

    var i = self.tilesets.len;
    while (i > 0) {
        i -= 1;
        const ref = &self.tilesets[i];
        if (ref.first_gid <= raw_gid) {
            const tile = ref.tileset.tiles.getPtr(raw_gid - ref.first_gid) orelse return null;
            return .{
                .tile = tile,
                .tileset = &ref.tileset,
                .first_gid = ref.first_gid,
                .flags = decoded.flags,
            };
        }
    }
    return null;
}

/// Finds first object by class, searching recursively through group layers.
pub fn findObjectByClass(self: *const Map, class: []const u8) ?*const Object {
    return findObjectByClassInLayers(self.layers, class);
}

fn findObjectByClassInLayers(layers: []const Layer, class: []const u8) ?*const Object {
    for (layers) |*layer| {
        switch (layer.content) {
            .object_group => |*og| if (og.getByClass(class)) |object| return object,
            .group => |group| if (findObjectByClassInLayers(group.layers, class)) |object| return object,
            else => {},
        }
    }
    return null;
}

/// Finds first object by name, searching recursively through group layers.
pub fn findObject(self: *const Map, name: []const u8) ?*const Object {
    return findObjectInLayers(self.layers, name);
}

fn findObjectInLayers(layers: []const Layer, name: []const u8) ?*const Object {
    for (layers) |*layer| {
        switch (layer.content) {
            .object_group => |*og| if (og.get(name)) |object| return object,
            .group => |group| if (findObjectInLayers(group.layers, name)) |object| return object,
            else => {},
        }
    }
    return null;
}

/// Finds first layer by name, searching recursively through group layers.
pub fn findLayer(self: *const Map, name: []const u8) ?*const Layer {
    return findLayerInLayers(self.layers, name);
}

fn findLayerInLayers(layers: []const Layer, name: []const u8) ?*const Layer {
    for (layers) |*layer| {
        if (std.mem.eql(u8, layer.name, name)) return layer;
        if (layer.content == .group) {
            if (findLayerInLayers(layer.content.group.layers, name)) |found| return found;
        }
    }
    return null;
}

/// Finds first layer by class, searching recursively through group layers.
pub fn findLayerByClass(self: *const Map, class: []const u8) ?*const Layer {
    return findLayerByClassInLayers(self.layers, class);
}

fn findLayerByClassInLayers(layers: []const Layer, class: []const u8) ?*const Layer {
    for (layers) |*layer| {
        if (layer.class) |layer_class| {
            if (std.mem.eql(u8, class, layer_class)) return layer;
        }
        if (layer.content == .group) {
            if (findLayerByClassInLayers(layer.content.group.layers, class)) |found| return found;
        }
    }
    return null;
}

/// Finds all layers by class, searching recursively through group layers and appending matches to `out`.
pub fn findLayersByClass(self: *const Map, allocator: Allocator, class: []const u8, out: *std.ArrayList(*const Layer)) !void {
    try findLayersByClassInLayers(self.layers, allocator, class, out);
}

fn findLayersByClassInLayers(layers: []const Layer, allocator: Allocator, class: []const u8, out: *std.ArrayList(*const Layer)) !void {
    for (layers) |*layer| {
        if (layer.class) |layer_class| {
            if (std.mem.eql(u8, class, layer_class)) try out.append(allocator, layer);
        }
        if (layer.content == .group) {
            try findLayersByClassInLayers(layer.content.group.layers, allocator, class, out);
        }
    }
}

pub fn pixelWidth(self: *const Map) u64 {
    return @as(u64, self.width) * @as(u64, self.tile_width);
}

pub fn pixelHeight(self: *const Map) u64 {
    return @as(u64, self.height) * @as(u64, self.tile_height);
}

/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#map
const JsonMap = struct {
    /// Hex-formatted color (#RRGGBB or #AARRGGBB)
    backgroundcolor: ?tmz.Color = null,
    class: ?[]const u8 = null,
    /// Number of tile rows
    height: u32,
    /// Length of the side of a hex tile in pixels (hexagonal maps only)
    hexsidelength: ?u32 = null,
    infinite: bool = false,
    layers: ?[]Layer.JsonLayer = null,
    orientation: Orientation,
    parallaxoriginx: ?f32 = 0,
    parallaxoriginy: ?f32 = 0,
    properties: ?[]Property = null,
    /// currently only supported for orthogonal maps
    renderorder: ?RenderOrder = null,
    /// staggered / hexagonal maps only
    staggeraxis: ?StaggerAxis = null,
    /// staggered / hexagonal maps only
    staggerindex: ?StaggerIndex = null,
    /// Map grid height
    tileheight: u32,
    tilesets: ?[]Tileset.JsonTileset = null,
    /// Map grid width
    tilewidth: u32,
    /// Number of tile columns
    width: u32,
};

pub const Gid = packed struct(u32) {
    // Packed structs lay fields out LSB → MSB, so the 28-bit ID comes before
    // Tiled's 4 high flip/rotation flag bits.
    gid: u28,
    flags: Flags,

    pub fn fromInt(item: u32) Gid {
        return @bitCast(item);
    }
};

pub const Flags = packed struct(u4) {
    rotated_120: bool = false,
    flipped_diagonally: bool = false,
    flipped_vertically: bool = false,
    flipped_horizontally: bool = false,

    pub const clear: Flags = .{};
};

const Map = @This();

const tmz = @import("root.zig");
const Layer = tmz.Layer;
const Object = tmz.Object;
const Color = tmz.Color;
const Tileset = tmz.Tileset;
const Tile = tmz.Tile;
const Property = tmz.Property;

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
