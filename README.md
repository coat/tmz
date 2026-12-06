# tmz

A library for parsing [Tiled](https://www.mapeditor.org/) maps.

```zig
const std = @import("std");
const tmz = @import("tmz");

pub fn main(init: std.process.Init) !void {
    var map = try tmz.Map.initFromFile(init.io, .cwd(), init.gpa, "map.tmj");
    defer map.deinit(init.gpa);

    std.debug.print("Map size: {d} × {d}\n", .{ map.width, map.height });
}
```

## Features

Parses Maps and Tilesets in [JSON
Format](https://doc.mapeditor.org/en/stable/reference/json-map-format/) -
`.tmj` and `.tsj`.

## Installation

### Zig

1. Add `tmz` as a dependency in your `build.zig.zon`:

```bash
zig fetch --save git+https://codeberg.org/sadbeast/tmz.git
```

2. Add module to `build.zig`:

```zig
const tmz = b.dependency("tmz", .{ .target = target, .optimize = optimize });

exe.root_module.addImport("tmz", tmz.module("tmz"));
```

## Usage

### Maps

```zig
var map = try tmz.Map.initFromFile(io, dir, allocator, "map.tmj");
defer map.deinit(allocator);

std.debug.print("Map size: {d} x {d}\n", .{ map.width, map.height });

const object = map.findObject("player");
if (object) |player| {
  std.debug.print("Player position: {d},{d}\n", .{ player.x, player.y });
}

const ground_layer = map.findLayer("ground");
if (ground_layer) |layer| {
  for (layer.content.tile_layer.data.items) |gid| {
    const result = map.getTile(gid);
    if (result) |r| {
      drawTile(r.tileset.image, r.tile.x, r.tile.y);
    }
  }
}
```

`initFromSlice` and `initFromFile` expect a [JSON Map Format
(.tmj)](https://doc.mapeditor.org/en/stable/reference/json-map-format/#map)
document.

### Tilesets

```zig
var tileset = try tmz.Tileset.initFromSlice(io, dir, allocator, @embedFile("tileset.tsj"));
defer tileset.deinit(allocator);

if (tileset.image) |image| {
    std.debug.print("Tileset image: {s}\n", .{ image });
}
```

`initFromSlice` and `initFromFile` expect a [JSON Map Format Tileset
(.tsj)](https://doc.mapeditor.org/en/stable/reference/json-map-format/#tileset)
document.

An `Io` instance and base `Io.Dir` are used for loading files (tilesets, templates, etc.). `initFromFile` resolves external references relative to the file's directory.

## Building

Building the library requires [Zig
0.17.1](https://ziglang.org/download/#release-0.17.1).

### Development Environment

#### Nix

If you have Nix installed, simply use the included flake to get an environment
with Zig installed:

```sh
nix develop
```

If you have `direnv` installed, run `direnv allow` to automatically load the
dev shell when changing into the project directory.

## Prior Art

[tmx](https://github.com/baylej/tmx) - portable C library to load TMX maps with
[great documentation](https://libtmx.readthedocs.io/en/latest/) used as
inspiration.

[libtmj](https://github.com/Zer0-One/libtmj) - Another great C library for JSON
formatted Maps and Tilesets
