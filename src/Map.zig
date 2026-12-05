height: u32,
width: u32,
tile_width: u32,
tile_height: u32,
infinite: bool,
orientation: Orientation,

layers: std.StringHashMapUnmanaged(Layer),
properties: std.StringHashMapUnmanaged(Property),
tilesets: std.ArrayList(Tileset),

background_color: ?Color = null,
class: ?[]const u8,

pub const Orientation = enum { orthogonal, isometric, staggered, hexagonal };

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

        .background_color = if (json_map.backgroundcolor) |color| color else null,
        .class = if (json_map.class) |c| try alloc.dupe(u8, c) else null,
        .tilesets = .empty,
        .layers = .empty,
        .properties = .empty,
    };
    errdefer map.deinit(alloc);

    if (json_map.tilesets) |json_tilesets| {
        for (json_tilesets) |json_tileset| {
            var tileset = try Tileset.fromJson(io, dir, alloc, json_tileset);
            errdefer tileset.deinit(alloc);
            try map.tilesets.append(alloc, tileset);
        }
    }

    if (json_map.layers) |json_layers| {
        for (json_layers) |json_layer| {
            var layer = try Layer.fromJson(io, dir, alloc, json_layer);
            errdefer layer.deinit(alloc);
            if (map.layers.fetchRemove(layer.name)) |old| {
                var old_layer = old.value;
                old_layer.deinit(alloc);
            }
            try map.layers.put(alloc, layer.name, layer);
        }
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

    var layers_it = self.layers.valueIterator();
    while (layers_it.next()) |layer| {
        layer.*.deinit(allocator);
    }
    self.layers.deinit(allocator);

    for (self.tilesets.items) |*tileset| {
        tileset.deinit(allocator);
    }
    self.tilesets.deinit(allocator);

    var properties_it = self.properties.valueIterator();
    while (properties_it.next()) |prop| {
        prop.*.deinit(allocator);
    }
    self.properties.deinit(allocator);
}

pub const TileResult = struct {
    tile: Tile,
    tileset: Tileset,
};

pub fn getTile(self: Map, gid: u32) ?TileResult {
    const raw_gid: u32 = Gid.fromInt(gid).gid;
    if (raw_gid == 0) return null;

    var i = self.tilesets.items.len;
    while (i > 0) {
        i -= 1;
        const tileset = self.tilesets.items[i];
        if (tileset.first_gid <= raw_gid) {
            const tile = tileset.tiles.get(raw_gid - tileset.first_gid) orelse return null;
            return .{ .tile = tile, .tileset = tileset };
        }
    }
    return null;
}

/// Finds first object by class, searching recursively through group layers.
pub fn findObjectByClass(self: Map, class: []const u8) ?Object {
    return findObjectByClassInLayers(self.layers, class);
}

fn findObjectByClassInLayers(layers: std.StringHashMapUnmanaged(Layer), class: []const u8) ?Object {
    var layer_it = layers.valueIterator();
    while (layer_it.next()) |layer| {
        switch (layer.content) {
            .object_group => |og| if (og.getByClass(class)) |object| return object,
            .group => |group| if (findObjectByClassInLayers(group.layers, class)) |object| return object,
            else => {},
        }
    }
    return null;
}

/// Finds first object by name, searching recursively through group layers.
pub fn findObject(self: Map, name: []const u8) ?Object {
    return findObjectInLayers(self.layers, name);
}

fn findObjectInLayers(layers: std.StringHashMapUnmanaged(Layer), name: []const u8) ?Object {
    var it = layers.valueIterator();
    while (it.next()) |layer| {
        switch (layer.content) {
            .object_group => |og| if (og.get(name)) |object| return object,
            .group => |group| if (findObjectInLayers(group.layers, name)) |object| return object,
            else => {},
        }
    }
    return null;
}

/// Finds first layer by name, searching recursively through group layers.
pub fn findLayer(self: Map, name: []const u8) ?Layer {
    return findLayerInLayers(self.layers, name);
}

fn findLayerInLayers(layers: std.StringHashMapUnmanaged(Layer), name: []const u8) ?Layer {
    if (layers.get(name)) |layer| return layer;
    var it = layers.valueIterator();
    while (it.next()) |layer| {
        if (layer.content == .group) {
            if (findLayerInLayers(layer.content.group.layers, name)) |found| return found;
        }
    }
    return null;
}

/// Finds first layer by class, searching recursively through group layers.
pub fn findLayerByClass(self: Map, class: []const u8) ?Layer {
    return findLayerByClassInLayers(self.layers, class);
}

fn findLayerByClassInLayers(layers: std.StringHashMapUnmanaged(Layer), class: []const u8) ?Layer {
    var it = layers.valueIterator();
    while (it.next()) |layer| {
        if (layer.class) |layer_class| {
            if (std.mem.eql(u8, class, layer_class)) return layer.*;
        }
        if (layer.content == .group) {
            if (findLayerByClassInLayers(layer.content.group.layers, class)) |found| return found;
        }
    }
    return null;
}

/// Finds all layers by class, searching recursively through group layers and appending matches to `out`.
pub fn findLayersByClass(self: Map, allocator: Allocator, class: []const u8, out: *std.ArrayList(Layer)) !void {
    try findLayersByClassInLayers(self.layers, allocator, class, out);
}

fn findLayersByClassInLayers(layers: std.StringHashMapUnmanaged(Layer), allocator: Allocator, class: []const u8, out: *std.ArrayList(Layer)) !void {
    var it = layers.valueIterator();
    while (it.next()) |layer| {
        if (layer.class) |layer_class| {
            if (std.mem.eql(u8, class, layer_class)) try out.append(allocator, layer.*);
        }
        if (layer.content == .group) {
            try findLayersByClassInLayers(layer.content.group.layers, allocator, class, out);
        }
    }
}

pub fn pixelWidth(self: Map) u32 {
    return self.width * self.tile_width;
}

pub fn pixelHeight(self: Map) u32 {
    return self.height * self.tile_height;
}

/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#map
const JsonMap = struct {
    /// Hex-formatted color (#RRGGBB or #AARRGGBB)
    backgroundcolor: ?tmz.Color = null,
    class: ?[]const u8 = null,
    /// The compression level to use for tile layer data (defaults to -1, which means to use the algorithm default)
    // TODO: actually support this?
    compressionlevel: i32 = -1,
    /// Number of tile rows
    height: u32,
    /// Length of the side of a hex tile in pixels (hexagonal maps only)
    hexsidelength: ?u32 = null,
    infinite: bool,
    layers: ?[]Layer.JsonLayer = null,
    /// Auto-increments for each layer
    nextlayerid: u32,
    /// Auto-increments for each placed object
    // next_object_id: u32,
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
    tiledversion: []const u8,
    /// Map grid height
    tileheight: u32,
    tilesets: ?[]Tileset.JsonTileset = null,
    /// Map grid width
    tilewidth: u32,
    version: []const u8,
    /// Number of tile columns
    width: u32,

    pub const RenderOrder = enum { @"right-down", @"right-up", @"left-down", @"left-up" };
    pub const StaggerAxis = enum { x, y };
    pub const StaggerIndex = enum { odd, even };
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
const innerParseFromValue = std.json.innerParseFromValue;
const Allocator = std.mem.Allocator;
