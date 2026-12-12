pub const Tileset = struct {
    columns: u32,
    tilecount: u32,
    tile_width: u32,
    tile_height: u32,

    image: ?[]const u8 = null,

    tiles: std.AutoHashMapUnmanaged(u32, Tile),
    properties: std.StringHashMapUnmanaged(Property),

    pub const LoadError = Allocator.Error ||
        Io.Dir.ReadFileAllocError ||
        Io.Dir.OpenError ||
        std.json.ParseError(std.json.Scanner) ||
        std.json.ParseFromValueError ||
        error{MissingField};

    pub fn initFromSlice(io: Io, dir: Io.Dir, allocator: Allocator, json: []const u8) LoadError!Tileset {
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

        return try fromJson(io, dir, allocator, json_tileset);
    }

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_tileset: JsonTileset) LoadError!Tileset {
        if (json_tileset.source) |source| {
            return initFromFile(io, dir, allocator, source);
        }

        var tileset: Tileset = .{
            .columns = json_tileset.columns orelse 0,
            .tilecount = json_tileset.tilecount orelse 0,
            .tile_width = json_tileset.tilewidth orelse 0,
            .tile_height = json_tileset.tileheight orelse 0,

            .image = if (json_tileset.image) |image| try allocator.dupe(u8, image) else null,

            .tiles = .empty,
            .properties = .empty,
        };
        errdefer tileset.deinit(allocator);

        if (json_tileset.tiles) |json_tiles| {
            for (json_tiles) |json_tile| {
                var tile = try Tile.fromJson(allocator, json_tile, tileset);
                errdefer tile.deinit(allocator);
                if (tileset.tiles.fetchRemove(tile.id)) |old| {
                    var old_tile = old.value;
                    old_tile.deinit(allocator);
                }
                try tileset.tiles.put(allocator, tile.id, tile);
            }
        }

        // Only spritesheet tilesets have a column grid - image collections set columns = 0.
        if (tileset.columns > 0) {
            var x: u32 = 0;
            var y: u32 = 0;
            var tile_id: u32 = 0;

            while (tile_id < tileset.tilecount) : (tile_id += 1) {
                const tile_x = x * (tileset.tile_width + json_tileset.spacing) + json_tileset.margin;
                const tile_y = y * (tileset.tile_height + json_tileset.spacing) + json_tileset.margin;

                if (tileset.tiles.getPtr(tile_id)) |t| {
                    t.x = tile_x;
                    t.y = tile_y;
                } else {
                    try tileset.tiles.put(allocator, tile_id, .{
                        .id = tile_id,
                        .x = tile_x,
                        .y = tile_y,
                        .width = tileset.tile_width,
                        .height = tileset.tile_height,
                    });
                }

                if (x + 1 >= tileset.columns) {
                    y += 1;
                    x = 0;
                } else {
                    x += 1;
                }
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
        const json = try tmz.readFileAlloc(io, dir, path, allocator);
        defer allocator.free(json);

        if (Io.Dir.path.dirname(path)) |dirname| {
            var base_dir = try dir.openDir(io, dirname, .{});
            defer base_dir.close(io);
            return initFromSlice(io, base_dir, allocator, json);
        }

        return initFromSlice(io, dir, allocator, json);
    }

    pub fn deinit(self: *Tileset, allocator: Allocator) void {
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
        columns: ?u32 = null,
        tilecount: ?u32 = null,
        firstgid: ?u32 = 1,
        margin: u32 = 0,
        source: ?[]const u8 = null,
        spacing: u32 = 0,
        image: ?[]const u8 = null,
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
    animation: ?[]const Frame = null,

    pub const JsonTile = struct {
        id: u32,
        x: ?u32 = null,
        y: ?u32 = null,
        width: ?u32 = null,
        height: ?u32 = null,
        animation: ?[]const Frame = null,
    };

    pub fn fromJson(allocator: Allocator, json_tile: JsonTile, tileset: Tileset) !Tile {
        return .{
            .id = json_tile.id,
            .x = json_tile.x orelse 0,
            .y = json_tile.y orelse 0,
            .width = json_tile.width orelse tileset.tile_width,
            .height = json_tile.height orelse tileset.tile_height,
            .animation = if (json_tile.animation) |animation| try allocator.dupe(Frame, animation) else null,
        };
    }

    pub fn deinit(self: *Tile, allocator: Allocator) void {
        if (self.animation) |animation| allocator.free(animation);
    }
};

pub const Frame = struct {
    duration: u32,
    tileid: u32,
};

const tmz = @import("root.zig");
const Property = @import("Property.zig");

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
