pub const Tileset = struct {
    name: []const u8,
    class: ?[]const u8 = null,
    columns: u32,
    tile_count: u32,
    tile_width: u32,
    tile_height: u32,
    margin: u32 = 0,
    spacing: u32 = 0,

    image: ?[]const u8 = null,
    image_width: ?u32 = null,
    image_height: ?u32 = null,
    transparent_color: ?Color = null,

    tiles: std.AutoHashMapUnmanaged(u32, Tile),
    properties: std.StringHashMapUnmanaged(Property),

    pub const LoadError = tmz.Layer.LoadError;
    pub const max_source_depth: usize = 8;

    pub fn initFromSlice(io: Io, dir: Io.Dir, allocator: Allocator, json: []const u8) LoadError!Tileset {
        return initFromSliceDepth(io, dir, allocator, json, 0);
    }

    fn initFromSliceDepth(io: Io, dir: Io.Dir, allocator: Allocator, json: []const u8, depth: usize) LoadError!Tileset {
        var arena_state = std.heap.ArenaAllocator.init(allocator);
        defer arena_state.deinit();
        const arena = arena_state.allocator();

        const parsed_value = try std.json.parseFromSliceLeaky(
            std.json.Value,
            arena,
            json,
            .{ .ignore_unknown_fields = true },
        );

        const json_tileset = try std.json.parseFromValueLeaky(
            JsonTileset,
            arena,
            parsed_value,
            .{ .ignore_unknown_fields = true },
        );

        return try fromJsonDepth(io, dir, allocator, json_tileset, depth);
    }

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_tileset: JsonTileset) LoadError!Tileset {
        return fromJsonDepth(io, dir, allocator, json_tileset, 0);
    }

    fn fromJsonDepth(io: Io, dir: Io.Dir, allocator: Allocator, json_tileset: JsonTileset, depth: usize) LoadError!Tileset {
        if (json_tileset.source) |source| {
            if (depth >= max_source_depth) return error.SourceRecursionLimit;
            return initFromFileDepth(io, dir, allocator, source, depth + 1);
        }

        var tileset: Tileset = .{
            .name = "",
            .class = null,
            .columns = json_tileset.columns orelse 0,
            .tile_count = json_tileset.tilecount orelse 0,
            .tile_width = json_tileset.tilewidth orelse 0,
            .tile_height = json_tileset.tileheight orelse 0,
            .margin = json_tileset.margin,
            .spacing = json_tileset.spacing,

            .image = null,
            .image_width = json_tileset.imagewidth,
            .image_height = json_tileset.imageheight,
            .transparent_color = json_tileset.transparentcolor,

            .tiles = .empty,
            .properties = .empty,
        };
        errdefer tileset.deinit(allocator);

        if (json_tileset.name) |n| {
            if (n.len > 0) tileset.name = try allocator.dupe(u8, n);
        }
        if (json_tileset.class) |c| {
            tileset.class = try allocator.dupe(u8, c);
        }
        if (json_tileset.image) |img| {
            tileset.image = try allocator.dupe(u8, img);
        }

        // Only spritesheet tilesets have a column grid - image collections set columns = 0.
        if (tileset.columns > 0) {
            const step_x = try std.math.add(u32, tileset.tile_width, tileset.spacing);
            const step_y = try std.math.add(u32, tileset.tile_height, tileset.spacing);

            var x: u32 = 0;
            var y: u32 = 0;
            var tile_id: u32 = 0;

            while (tile_id < tileset.tile_count) : (tile_id += 1) {
                const tile_x = try std.math.add(u32, try std.math.mul(u32, x, step_x), tileset.margin);
                const tile_y = try std.math.add(u32, try std.math.mul(u32, y, step_y), tileset.margin);

                try tileset.tiles.put(allocator, tile_id, .{
                    .id = tile_id,
                    .x = tile_x,
                    .y = tile_y,
                    .width = tileset.tile_width,
                    .height = tileset.tile_height,
                });

                if (x + 1 >= tileset.columns) {
                    y += 1;
                    x = 0;
                } else {
                    x += 1;
                }
            }
        }

        if (json_tileset.tiles) |json_tiles| {
            for (json_tiles) |json_tile| {
                const existing = tileset.tiles.get(json_tile.id);
                const default_x = if (existing) |t| t.x else 0;
                const default_y = if (existing) |t| t.y else 0;

                var tile = try Tile.fromJson(io, dir, allocator, json_tile, &tileset, default_x, default_y);
                errdefer tile.deinit(allocator);
                if (tileset.tiles.fetchRemove(tile.id)) |old| {
                    var old_tile = old.value;
                    old_tile.deinit(allocator);
                }
                try tileset.tiles.put(allocator, tile.id, tile);
            }
        }

        if (json_tileset.properties) |properties| {
            for (properties) |property| {
                var prop = try Property.fromJson(allocator, property);
                errdefer prop.deinit(allocator);
                if (tileset.properties.fetchRemove(prop.name)) |old| {
                    var old_prop = old.value;
                    old_prop.deinit(allocator);
                }
                try tileset.properties.put(allocator, prop.name, prop);
            }
        }

        return tileset;
    }

    /// Loads a `.tsj` tileset from `path` inside `dir`, resolving any nested
    /// `source` tileset relative to this file's directory.
    pub fn initFromFile(io: Io, dir: Io.Dir, allocator: Allocator, path: []const u8) LoadError!Tileset {
        return initFromFileDepth(io, dir, allocator, path, 0);
    }

    fn initFromFileDepth(io: Io, dir: Io.Dir, allocator: Allocator, path: []const u8, depth: usize) LoadError!Tileset {
        const json = try tmz.readFileAlloc(io, dir, path, allocator);
        defer allocator.free(json);

        if (Io.Dir.path.dirname(path)) |dirname| {
            var base_dir = try dir.openDir(io, dirname, .{});
            defer base_dir.close(io);
            return initFromSliceDepth(io, base_dir, allocator, json, depth);
        }

        return initFromSliceDepth(io, dir, allocator, json, depth);
    }

    pub fn deinit(self: *Tileset, allocator: Allocator) void {
        if (self.name.len > 0) allocator.free(self.name);
        if (self.class) |class| allocator.free(class);
        if (self.image) |image| allocator.free(image);

        var tiles_it = self.tiles.valueIterator();
        while (tiles_it.next()) |value_ptr| {
            value_ptr.*.deinit(allocator);
        }

        self.tiles.deinit(allocator);

        var properties_it = self.properties.valueIterator();
        while (properties_it.next()) |value_ptr| {
            value_ptr.*.deinit(allocator);
        }
        self.properties.deinit(allocator);
    }

    pub const JsonTileset = struct {
        name: ?[]const u8 = null,
        class: ?[]const u8 = null,
        columns: ?u32 = null,
        tilecount: ?u32 = null,
        firstgid: ?u32 = 1,
        margin: u32 = 0,
        source: ?[]const u8 = null,
        spacing: u32 = 0,
        image: ?[]const u8 = null,
        imagewidth: ?u32 = null,
        imageheight: ?u32 = null,
        transparentcolor: ?Color = null,
        tiles: ?[]Tile.JsonTile = null,
        tilewidth: ?u32 = null,
        tileheight: ?u32 = null,
        properties: ?[]Property = null,
    };
};

pub const Tile = struct {
    id: u32 = 0,
    x: u32 = 0,
    y: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    image: ?[]const u8 = null,
    image_width: ?u32 = null,
    image_height: ?u32 = null,
    class: ?[]const u8 = null,
    animation: ?[]const Frame = null,
    properties: std.StringHashMapUnmanaged(Property) = .empty,
    object_group: ?tmz.layer.ObjectGroup = null,

    pub const JsonObjectGroup = struct {
        draworder: ?tmz.layer.ObjectGroup.DrawOrder = .topdown,
        objects: ?[]tmz.Object.JsonObject = null,
    };

    pub const JsonTile = struct {
        id: u32,
        x: ?u32 = null,
        y: ?u32 = null,
        width: ?u32 = null,
        height: ?u32 = null,
        image: ?[]const u8 = null,
        imagewidth: ?u32 = null,
        imageheight: ?u32 = null,
        class: ?[]const u8 = null,
        type: ?[]const u8 = null,
        animation: ?[]const Frame = null,
        properties: ?[]Property = null,
        objectgroup: ?JsonObjectGroup = null,
    };

    pub fn fromJson(
        io: Io,
        dir: Io.Dir,
        allocator: Allocator,
        json_tile: JsonTile,
        tileset: *const Tileset,
        default_x: u32,
        default_y: u32,
    ) Tileset.LoadError!Tile {
        const image = if (json_tile.image) |img| try allocator.dupe(u8, img) else null;
        errdefer if (image) |img| allocator.free(img);

        const class = if (json_tile.class orelse json_tile.type) |c| try allocator.dupe(u8, c) else null;
        errdefer if (class) |c| allocator.free(c);

        const animation = if (json_tile.animation) |anim| try allocator.dupe(Frame, anim) else null;
        errdefer if (animation) |anim| allocator.free(anim);

        var properties: std.StringHashMapUnmanaged(Property) = .empty;
        errdefer {
            var it = properties.valueIterator();
            while (it.next()) |prop| prop.deinit(allocator);
            properties.deinit(allocator);
        }

        if (json_tile.properties) |props| {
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

        var object_group = if (json_tile.objectgroup) |og|
            try tmz.layer.ObjectGroup.fromObjects(io, dir, allocator, og.objects, og.draworder orelse .topdown)
        else
            null;
        errdefer if (object_group) |*og| og.deinit(allocator);

        return .{
            .id = json_tile.id,
            .x = json_tile.x orelse default_x,
            .y = json_tile.y orelse default_y,
            .width = json_tile.width orelse json_tile.imagewidth orelse tileset.tile_width,
            .height = json_tile.height orelse json_tile.imageheight orelse tileset.tile_height,
            .image = image,
            .image_width = json_tile.imagewidth,
            .image_height = json_tile.imageheight,
            .class = class,
            .animation = animation,
            .properties = properties,
            .object_group = object_group,
        };
    }

    pub fn deinit(self: *Tile, allocator: Allocator) void {
        if (self.image) |img| allocator.free(img);
        if (self.class) |c| allocator.free(c);
        if (self.animation) |animation| allocator.free(animation);
        if (self.object_group) |*og| og.deinit(allocator);

        var properties_it = self.properties.valueIterator();
        while (properties_it.next()) |prop| {
            prop.*.deinit(allocator);
        }
        self.properties.deinit(allocator);
    }
};

pub const Frame = struct {
    duration: u32,
    tile_id: u32,

    pub fn jsonParseFromValue(allocator: Allocator, source: std.json.Value, options: std.json.ParseOptions) std.json.ParseFromValueError!Frame {
        if (source != .object) return error.UnexpectedToken;
        const obj = source.object;
        return .{
            .duration = try std.json.innerParseFromValue(u32, allocator, obj.get("duration") orelse return error.MissingField, options),
            .tile_id = try std.json.innerParseFromValue(u32, allocator, obj.get("tileid") orelse return error.MissingField, options),
        };
    }
};

const tmz = @import("root.zig");
const Color = tmz.Color;
const Property = @import("Property.zig");

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
