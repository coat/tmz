pub const Layer = struct {
    id: u32,
    name: []const u8,
    content: LayerContent,
    visible: bool,
    opacity: f32 = 1,
    offset_x: f32 = 0,
    offset_y: f32 = 0,
    parallax_x: f32 = 1,
    parallax_y: f32 = 1,
    tint_color: ?Color = null,
    start_x: ?i32 = null,
    start_y: ?i32 = null,
    locked: bool = false,
    class: ?[]const u8 = null,
    properties: std.StringHashMapUnmanaged(Property),

    pub const LoadError = Allocator.Error ||
        Io.Dir.ReadFileAllocError ||
        Io.Dir.OpenError ||
        std.json.ParseError(std.json.Scanner) ||
        std.json.ParseFromValueError ||
        std.base64.Error ||
        Io.Reader.StreamError ||
        error{ MissingField, DataSizeMismatch, Overflow, StreamTooLong, EndOfStream, SourceRecursionLimit };

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_layer: JsonLayer) LoadError!Layer {
        var properties: std.StringHashMapUnmanaged(Property) = .empty;
        errdefer {
            var it = properties.valueIterator();
            while (it.next()) |prop| prop.deinit(allocator);
            properties.deinit(allocator);
        }

        if (json_layer.properties) |props| {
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

        const class = if (json_layer.class) |c| try allocator.dupe(u8, c) else null;
        errdefer if (class) |c| allocator.free(c);

        const name = try allocator.dupe(u8, json_layer.name);
        errdefer allocator.free(name);

        const content = try LayerContent.fromJson(io, dir, allocator, json_layer);

        return .{
            .class = class,
            .id = json_layer.id,
            .name = name,
            .visible = json_layer.visible,
            .opacity = json_layer.opacity,
            .offset_x = json_layer.offsetx,
            .offset_y = json_layer.offsety,
            .parallax_x = json_layer.parallaxx,
            .parallax_y = json_layer.parallaxy,
            .tint_color = json_layer.tintcolor,
            .start_x = json_layer.startx,
            .start_y = json_layer.starty,
            .locked = json_layer.locked,
            .content = content,
            .properties = properties,
        };
    }

    pub fn deinit(self: *Layer, allocator: Allocator) void {
        if (self.class) |class| allocator.free(class);
        allocator.free(self.name);
        self.content.deinit(allocator);

        var properties_it = self.properties.valueIterator();
        while (properties_it.next()) |value_ptr| {
            value_ptr.*.deinit(allocator);
        }
        self.properties.deinit(allocator);
    }

    /// https://doc.mapeditor.org/en/stable/reference/json-map-format/#layer
    pub const JsonLayer = struct {
        /// `tilelayer` only.
        chunks: ?[]Chunk.JsonChunk = null,
        class: ?[]const u8 = null,
        /// `tilelayer` only.
        compression: ?Compression = null,
        /// Array of unsigned int (GIDs) or base64-encoded data.
        /// `tilelayer` only.
        layer_data: ?EncodedData = null,
        /// `objectgroup` only.
        draw_order: ?DrawOrder = .topdown,
        /// `tilelayer` only.
        encoding: ?Encoding = .csv,
        /// Row count. Same as map height for fixed-size maps.
        /// `tilelayer` only.
        height: ?u32 = null,
        /// Incremental ID - unique across all layers
        id: u32,
        /// `imagelayer` only
        image: ?[]const u8 = null,
        /// `group` only
        layers: ?[]JsonLayer = null,
        /// Whether layer is locked in the editor
        locked: bool = false,
        name: []const u8,
        /// `objectgroup` only.
        objects: ?[]Object.JsonObject = null,
        /// Horizontal layer offset in pixels
        offsetx: f32 = 0,
        /// Vertical layer offset in pixels
        offsety: f32 = 0,
        opacity: f32,
        parallaxx: f32 = 1,
        parallaxy: f32 = 1,
        properties: ?[]Property = null,
        /// `imagelayer` only
        repeatx: ?bool = null,
        /// `imagelayer` only
        repeaty: ?bool = null,
        /// X coordinate where layer content starts (for infinite maps)
        startx: ?i32 = null,
        /// Y coordinate where layer content starts (for infinite maps)
        starty: ?i32 = null,
        /// Hex-formatted tint color (#RRGGBB or #AARRGGBB) that is multiplied with any graphics drawn by this layer or any child layers
        tintcolor: ?Color = null,
        /// `imagelayer` only
        transparentcolor: ?Color = null,
        type: Type,
        visible: bool,
        /// Column count. Same as map width for fixed-size maps.
        /// `tilelayer` only.
        width: ?u32 = null,
        /// Horizontal layer offset in tiles. Always 0.
        x: i32 = 0,
        /// Vertical layer offset in tiles. Always 0.
        y: i32 = 0,

        pub const DrawOrder = ObjectGroup.DrawOrder;
        pub const Encoding = enum { csv, base64 };
        pub const Type = enum { tilelayer, objectgroup, imagelayer, group };

        pub fn jsonParseFromValue(allocator: Allocator, source: Value, options: ParseOptions) !JsonLayer {
            if (source != .object) return error.UnexpectedToken;
            const obj = source.object;

            var layer: JsonLayer = .{
                .class = if (obj.get("class")) |class| try innerParseFromValue([]const u8, allocator, class, options) else null,
                .compression = if (obj.get("compression")) |compression| try innerParseFromValue(Compression, allocator, compression, options) else null,
                .chunks = if (obj.get("chunks")) |chunks| try innerParseFromValue([]Chunk.JsonChunk, allocator, chunks, options) else null,
                .draw_order = if (obj.get("draworder")) |draworder| try innerParseFromValue(DrawOrder, allocator, draworder, options) else .topdown,
                .encoding = if (obj.get("encoding")) |encoding| try innerParseFromValue(Encoding, allocator, encoding, options) else .csv,
                .height = if (obj.get("height")) |height| try innerParseFromValue(u32, allocator, height, options) else null,

                .id = try innerParseFromValue(u32, allocator, obj.get("id") orelse return error.MissingField, options),
                .image = if (obj.get("image")) |image| try innerParseFromValue([]const u8, allocator, image, options) else null,
                .layers = if (obj.get("layers")) |layers| try innerParseFromValue([]JsonLayer, allocator, layers, options) else null,
                .locked = if (obj.get("locked")) |locked| try innerParseFromValue(bool, allocator, locked, options) else false,
                .name = if (obj.get("name")) |name| try innerParseFromValue([]const u8, allocator, name, options) else "",
                .objects = if (obj.get("objects")) |objects| try innerParseFromValue([]Object.JsonObject, allocator, objects, options) else null,
                .offsetx = if (obj.get("offsetx")) |offsetx| try innerParseFromValue(f32, allocator, offsetx, options) else 0,
                .offsety = if (obj.get("offsety")) |offsety| try innerParseFromValue(f32, allocator, offsety, options) else 0,
                .opacity = if (obj.get("opacity")) |opacity| try innerParseFromValue(f32, allocator, opacity, options) else 1,
                .parallaxx = if (obj.get("parallaxx")) |parallaxx| try innerParseFromValue(f32, allocator, parallaxx, options) else 1,
                .parallaxy = if (obj.get("parallaxy")) |parallaxy| try innerParseFromValue(f32, allocator, parallaxy, options) else 1,
                .properties = if (obj.get("properties")) |properties| try innerParseFromValue([]Property, allocator, properties, options) else null,
                .repeatx = if (obj.get("repeatx")) |repeatx| try innerParseFromValue(bool, allocator, repeatx, options) else null,
                .repeaty = if (obj.get("repeaty")) |repeaty| try innerParseFromValue(bool, allocator, repeaty, options) else null,
                .startx = if (obj.get("startx")) |startx| try innerParseFromValue(i32, allocator, startx, options) else null,
                .starty = if (obj.get("starty")) |starty| try innerParseFromValue(i32, allocator, starty, options) else null,
                .tintcolor = if (obj.get("tintcolor")) |tintcolor| try innerParseFromValue(Color, allocator, tintcolor, options) else null,
                .transparentcolor = if (obj.get("transparentcolor")) |transparentcolor| try innerParseFromValue(Color, allocator, transparentcolor, options) else null,
                .type = try innerParseFromValue(Type, allocator, obj.get("type") orelse return error.MissingField, options),
                .visible = if (obj.get("visible")) |visible| try innerParseFromValue(bool, allocator, visible, options) else true,
                .width = if (obj.get("width")) |width| try innerParseFromValue(u32, allocator, width, options) else null,
                .x = if (obj.get("x")) |x| try innerParseFromValue(i32, allocator, x, options) else 0,
                .y = if (obj.get("y")) |y| try innerParseFromValue(i32, allocator, y, options) else 0,
            };

            if (layer.type == .tilelayer) {
                if (obj.get("data")) |data| {
                    layer.layer_data = switch (layer.encoding orelse .csv) {
                        .csv => .{ .csv = try innerParseFromValue([]u32, allocator, data, options) },
                        .base64 => .{ .base64 = try innerParseFromValue([]const u8, allocator, data, options) },
                    };
                }
            }

            return layer;
        }
    };
};

pub const EncodedData = union(Layer.JsonLayer.Encoding) {
    csv: []u32,
    base64: []const u8,
};

pub const Compression = enum {
    none,
    zlib,
    gzip,
    zstd,

    pub fn jsonParseFromValue(_: Allocator, source: Value, _: ParseOptions) !@This() {
        return switch (source) {
            .string => |value| if (value.len == 0)
                .none
            else
                std.meta.stringToEnum(Compression, value) orelse return error.InvalidEnumTag,
            else => return error.UnexpectedToken,
        };
    }
};

pub const TileLayer = struct {
    data: []u32,
    chunks: ?[]Chunk = null,
    width: ?u32 = null,
    height: ?u32 = null,

    pub fn fromJson(allocator: Allocator, json_layer: Layer.JsonLayer) !TileLayer {
        const data: []u32 = if (json_layer.layer_data) |layer_data| switch (layer_data) {
            .csv => |csv| blk: {
                if (json_layer.width != null and json_layer.height != null) {
                    const expected_len = try std.math.mul(usize, json_layer.width.?, json_layer.height.?);
                    if (csv.len != expected_len) return error.DataSizeMismatch;
                }
                break :blk try allocator.dupe(u32, csv);
            },
            .base64 => |b64| blk: {
                const w = json_layer.width orelse return error.MissingField;
                const h = json_layer.height orelse return error.MissingField;
                const layer_size = try std.math.mul(usize, w, h);
                break :blk try parseBase64Data(allocator, b64, layer_size, json_layer.compression orelse .none);
            },
        } else &.{};
        errdefer if (data.len > 0) allocator.free(data);

        var chunks: ?[]Chunk = null;
        if (json_layer.chunks) |json_chunks| {
            const slice = try allocator.alloc(Chunk, json_chunks.len);
            var initialized: usize = 0;
            errdefer {
                for (slice[0..initialized]) |*chunk| chunk.deinit(allocator);
                allocator.free(slice);
            }
            for (json_chunks, 0..) |json_chunk, i| {
                slice[i] = try Chunk.fromJson(allocator, json_chunk, json_layer.compression orelse .none);
                initialized += 1;
            }
            chunks = slice;
        }
        return .{
            .data = data,
            .chunks = chunks,
            .width = json_layer.width,
            .height = json_layer.height,
        };
    }

    pub fn deinit(self: *TileLayer, allocator: Allocator) void {
        if (self.chunks) |chunks| {
            for (chunks) |*chunk| {
                chunk.deinit(allocator);
            }
            allocator.free(chunks);
        }
        if (self.data.len > 0) allocator.free(self.data);
    }
};

pub const ObjectGroup = struct {
    objects: []Object,
    draw_order: DrawOrder = .topdown,

    pub const DrawOrder = enum { topdown, index };

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_layer: Layer.JsonLayer) Layer.LoadError!ObjectGroup {
        return fromObjects(io, dir, allocator, json_layer.objects, json_layer.draw_order orelse .topdown);
    }

    pub fn fromObjects(
        io: Io,
        dir: Io.Dir,
        allocator: Allocator,
        maybe_objects: ?[]Object.JsonObject,
        draw_order: DrawOrder,
    ) Layer.LoadError!ObjectGroup {
        const json_objects = maybe_objects orelse return .{ .objects = &.{}, .draw_order = draw_order };
        const objects = try allocator.alloc(Object, json_objects.len);
        var initialized: usize = 0;
        errdefer {
            for (objects[0..initialized]) |*object| object.deinit(allocator);
            allocator.free(objects);
        }
        for (json_objects, 0..) |json_object, i| {
            objects[i] = try Object.fromJson(io, dir, allocator, json_object);
            initialized += 1;
        }

        return .{ .objects = objects, .draw_order = draw_order };
    }

    pub fn deinit(self: *ObjectGroup, allocator: Allocator) void {
        for (self.objects) |*object| {
            object.deinit(allocator);
        }
        if (self.objects.len > 0) allocator.free(self.objects);
    }

    pub fn getByClass(self: *const ObjectGroup, class: []const u8) ?*const Object {
        for (self.objects) |*object| {
            if (object.class) |object_class| {
                if (std.mem.eql(u8, object_class, class)) {
                    return object;
                }
            }
        }
        return null;
    }

    pub fn get(self: *const ObjectGroup, name: []const u8) ?*const Object {
        for (self.objects) |*object| {
            if (std.mem.eql(u8, object.name, name)) {
                return object;
            }
        }
        return null;
    }
};
pub const ImageLayer = struct {
    image: []const u8,
    repeat_x: bool,
    repeat_y: bool,
    transparent_color: ?Color = null,

    pub fn fromJson(allocator: Allocator, json_layer: Layer.JsonLayer) !ImageLayer {
        return .{
            .image = try allocator.dupe(u8, json_layer.image orelse ""),
            .repeat_x = json_layer.repeatx orelse false,
            .repeat_y = json_layer.repeaty orelse false,
            .transparent_color = json_layer.transparentcolor,
        };
    }

    pub fn deinit(self: *ImageLayer, allocator: Allocator) void {
        allocator.free(self.image);
    }
};

pub const Group = struct {
    layers: []Layer,

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_layer: Layer.JsonLayer) Layer.LoadError!Group {
        const json_layers = json_layer.layers orelse return .{ .layers = &.{} };
        const layers = try allocator.alloc(Layer, json_layers.len);
        var initialized: usize = 0;
        errdefer {
            for (layers[0..initialized]) |*l| l.deinit(allocator);
            allocator.free(layers);
        }
        for (json_layers, 0..) |sub_layer, i| {
            layers[i] = try Layer.fromJson(io, dir, allocator, sub_layer);
            initialized += 1;
        }
        return .{ .layers = layers };
    }

    pub fn deinit(self: *Group, allocator: Allocator) void {
        for (self.layers) |*l| {
            l.deinit(allocator);
        }
        if (self.layers.len > 0) allocator.free(self.layers);
    }
};

pub const LayerContent = union(enum) {
    tile_layer: TileLayer,
    object_group: ObjectGroup,
    image_layer: ImageLayer,
    group: Group,

    pub fn fromJson(io: Io, dir: Io.Dir, allocator: Allocator, json_layer: Layer.JsonLayer) Layer.LoadError!LayerContent {
        return switch (json_layer.type) {
            .tilelayer => .{ .tile_layer = try TileLayer.fromJson(allocator, json_layer) },
            .objectgroup => .{ .object_group = try ObjectGroup.fromJson(io, dir, allocator, json_layer) },
            .imagelayer => .{ .image_layer = try ImageLayer.fromJson(allocator, json_layer) },
            .group => .{ .group = try Group.fromJson(io, dir, allocator, json_layer) },
        };
    }

    pub fn deinit(self: *LayerContent, allocator: Allocator) void {
        switch (self.*) {
            .tile_layer => |*layer| layer.deinit(allocator),
            .object_group => |*og| og.deinit(allocator),
            .image_layer => |*image| image.deinit(allocator),
            .group => |*group| group.deinit(allocator),
        }
    }
};

/// https://doc.mapeditor.org/en/stable/reference/json-map-format/#chunk
pub const Chunk = struct {
    data: []u32,
    height: u32,
    width: u32,
    x: i32,
    y: i32,

    /// https://doc.mapeditor.org/en/stable/reference/json-map-format/#chunk
    pub const JsonChunk = struct {
        /// Array of unsigned int (GIDs) or base64-encoded data
        data: EncodedData,
        height: u32,
        width: u32,
        x: i32,
        y: i32,

        pub fn jsonParseFromValue(allocator: Allocator, source: Value, options: ParseOptions) !@This() {
            if (source != .object) return error.UnexpectedToken;
            const obj = source.object;

            const raw_data = obj.get("data") orelse return error.MissingField;
            const data: EncodedData = switch (raw_data) {
                .array => .{ .csv = try innerParseFromValue([]u32, allocator, raw_data, options) },
                .string => .{ .base64 = try innerParseFromValue([]const u8, allocator, raw_data, options) },
                else => return error.UnexpectedToken,
            };

            return .{
                .height = try innerParseFromValue(u32, allocator, obj.get("height") orelse return error.MissingField, options),
                .width = try innerParseFromValue(u32, allocator, obj.get("width") orelse return error.MissingField, options),
                .x = try innerParseFromValue(i32, allocator, obj.get("x") orelse return error.MissingField, options),
                .y = try innerParseFromValue(i32, allocator, obj.get("y") orelse return error.MissingField, options),
                .data = data,
            };
        }
    };

    pub fn fromJson(allocator: Allocator, json_chunk: JsonChunk, compression: Compression) !Chunk {
        const chunk_size = try std.math.mul(usize, json_chunk.width, json_chunk.height);
        const data: []u32 = switch (json_chunk.data) {
            .csv => |csv| blk: {
                if (csv.len != chunk_size) return error.DataSizeMismatch;
                break :blk try allocator.dupe(u32, csv);
            },
            .base64 => |b64| try parseBase64Data(allocator, b64, chunk_size, compression),
        };

        return .{
            .x = json_chunk.x,
            .y = json_chunk.y,
            .width = json_chunk.width,
            .height = json_chunk.height,

            .data = data,
        };
    }

    pub fn deinit(self: *Chunk, allocator: Allocator) void {
        allocator.free(self.data);
    }
};

// Decode base64 data (and optionally decompress) into a slice of u32 Global Tile Ids allocated on the heap, caller owns slice
fn parseBase64Data(allocator: Allocator, base64_data: []const u8, size: usize, compression: Compression) ![]u32 {
    const stride = @sizeOf(u32);
    const expected_bytes = try std.math.mul(usize, size, stride);
    if (expected_bytes == std.math.maxInt(usize)) return error.Overflow;

    const decoded_size = try base64_decoder.calcSizeForSlice(base64_data);
    if (compression == .none and decoded_size != expected_bytes)
        return error.DataSizeMismatch;

    const base64_decoded = try allocator.alloc(u8, decoded_size);
    defer allocator.free(base64_decoded);

    try base64_decoder.decode(base64_decoded, base64_data);

    const decoded = if (compression != .none)
        decompress(allocator, base64_decoded, compression, expected_bytes) catch |err| switch (err) {
            error.StreamTooLong => return error.DataSizeMismatch,
            else => |e| return e,
        }
    else
        base64_decoded;
    defer if (compression != .none) allocator.free(decoded);

    if (expected_bytes != decoded.len)
        return error.DataSizeMismatch;

    const data = try allocator.alloc(u32, size);

    for (data, 0..) |*tile, i| {
        const tile_index = i * stride;
        tile.* = std.mem.readInt(u32, decoded[tile_index..][0..stride], .little);
    }

    return data;
}

fn decompress(allocator: Allocator, compressed: []const u8, compression: Compression, max_bytes: usize) ![]u8 {
    var compressed_reader: std.Io.Reader = .fixed(compressed);
    const limit: Io.Limit = .limited(max_bytes);

    return switch (compression) {
        .gzip, .zlib => blk: {
            const format: std.compress.flate.Container = switch (compression) {
                .gzip => .gzip,
                .zlib => .zlib,
                else => unreachable,
            };
            var decompresser: std.compress.flate.Decompress = .init(&compressed_reader, format, &.{});
            break :blk try decompresser.reader.allocRemaining(allocator, limit);
        },
        .zstd => blk: {
            var decompresser: std.compress.zstd.Decompress = .init(&compressed_reader, &.{}, .{});
            break :blk try decompresser.reader.allocRemaining(allocator, limit);
        },
        .none => unreachable,
    };
}

const tmz = @import("root.zig");
const Color = tmz.Color;
const Property = tmz.Property;
const Object = tmz.Object;

const std = @import("std");
const Io = std.Io;
const base64_decoder = std.base64.standard.Decoder;
const ParseOptions = std.json.ParseOptions;
const Value = std.json.Value;
const Allocator = std.mem.Allocator;
const innerParseFromValue = std.json.innerParseFromValue;
