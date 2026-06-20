const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const zigaria_mod = b.addModule("zigaria", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zigaria", .module = zigaria_mod },
        },
    });

    const exe = b.addExecutable(.{
        .name = "zigaria",
        .root_module = exe_mod,
    });

    const proxy_mod = b.createModule(.{
        .root_source_file = b.path("src/proxy.zig"),
        .target = target,
        .optimize = optimize,
    });

    const proxy_exe = b.addExecutable(.{
        .name = "zigaria-proxy",
        .root_module = proxy_mod,
    });

    const dump_mod = b.createModule(.{
        .root_source_file = b.path("src/dump.zig"),
        .target = target,
        .optimize = optimize,
    });

    const dump_exe = b.addExecutable(.{
        .name = "zigaria-dump",
        .root_module = dump_mod,
    });

    b.installArtifact(exe);
    b.installArtifact(proxy_exe);
    b.installArtifact(dump_exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the server");
    run_step.dependOn(&run_cmd.step);

    const proxy_cmd = b.addRunArtifact(proxy_exe);
    proxy_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        proxy_cmd.addArgs(args);
    }

    const proxy_step = b.step("proxy", "Run the capture proxy");
    proxy_step.dependOn(&proxy_cmd.step);

    const dump_cmd = b.addRunArtifact(dump_exe);
    dump_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        dump_cmd.addArgs(args);
    }

    const dump_step = b.step("dump", "Dump captured Terraria packet frames");
    dump_step.dependOn(&dump_cmd.step);

    const lib_tests = b.addTest(.{
        .name = "zigaria-lib-tests",
        .root_module = zigaria_mod,
    });
    const run_lib_tests = b.addRunArtifact(lib_tests);

    const exe_tests = b.addTest(.{
        .name = "zigaria-exe-tests",
        .root_module = exe_mod,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);

    const proxy_tests = b.addTest(.{
        .name = "zigaria-proxy-tests",
        .root_module = proxy_mod,
    });
    const run_proxy_tests = b.addRunArtifact(proxy_tests);

    const dump_tests = b.addTest(.{
        .name = "zigaria-dump-tests",
        .root_module = dump_mod,
    });
    const run_dump_tests = b.addRunArtifact(dump_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_lib_tests.step);
    test_step.dependOn(&run_exe_tests.step);
    test_step.dependOn(&run_proxy_tests.step);
    test_step.dependOn(&run_dump_tests.step);

    const check_step = b.step("check", "Check that the project compiles");
    check_step.dependOn(&exe.step);
    check_step.dependOn(&proxy_exe.step);
    check_step.dependOn(&dump_exe.step);
    check_step.dependOn(&lib_tests.step);
    check_step.dependOn(&exe_tests.step);
    check_step.dependOn(&proxy_tests.step);
    check_step.dependOn(&dump_tests.step);
}
