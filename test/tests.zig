comptime {
    _ = @import("maps.zig");
    _ = @import("layers.zig");
    _ = @import("tilesets.zig");
    _ = @import("properties.zig");
    _ = @import("objects.zig");
}

pub fn openTestDir() !Io.Dir {
    return Io.Dir.cwd().openDir(std.testing.io, "test", .{});
}

const std = @import("std");
const Io = std.Io;
