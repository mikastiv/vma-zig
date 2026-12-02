const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const vulkan_lib = if (target.result.os.tag == .windows) "vulkan-1" else "vulkan";
    const vulkan_headers = b.dependency("vulkan_headers", .{}).path("include");

    const maybe_registry = b.option(std.Build.LazyPath, "registry", "Path to the Vulkan registry");
    const registry = maybe_registry orelse b.dependency("vulkan_headers", .{}).path("registry/vk.xml");
    const vk_gen = b.dependency("vulkan", .{}).artifact("vulkan-zig-generator");
    const vk_gen_cmd = b.addRunArtifact(vk_gen);
    vk_gen_cmd.addFileArg(registry);

    const vulkan = b.addModule("vulkan", .{
        .root_source_file = vk_gen_cmd.addOutputFileArg("vk.zig"),
        .target = target,
        .optimize = optimize,
    });

    const wf = b.addWriteFiles();

    const vma_include = b.dependency("vma", .{}).path("include");
    const vma_src = wf.add("vk_mem_alloc.cpp",
        \\#define VMA_IMPLEMENTATION
        \\#include "vk_mem_alloc.h"
    );
    const vma = b.addLibrary(.{
        .name = "vma",
        .root_module = b.createModule(.{
            .optimize = optimize,
            .target = target,
            .link_libcpp = true,
        }),
    });
    vma.root_module.addCSourceFile(.{ .file = vma_src });
    vma.root_module.addIncludePath(vma_include);
    vma.root_module.addIncludePath(vulkan_headers);

    const translate_c = b.addTranslateC(.{
        .root_source_file = vma_include.path(b, "vk_mem_alloc.h"),
        .target = target,
        .optimize = optimize,
    });
    translate_c.addIncludePath(vulkan_headers);

    const vma_zig = b.addModule("vma-zig", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "vulkan", .module = vulkan },
            .{ .name = "c", .module = translate_c.createModule() },
        },
    });
    vma_zig.addIncludePath(vma_include);
    vma_zig.addIncludePath(vulkan_headers);
    vma_zig.linkLibrary(vma);
    vma_zig.linkSystemLibrary(vulkan_lib, .{});

    const translate_c_output = b.addInstallFile(translate_c.getOutput(), "vk_mem_alloc.zig");
    b.getInstallStep().dependOn(&translate_c_output.step);

    const install_vma_header = b.addInstallFile(vma_include.path(b, "vk_mem_alloc.h"), "vk_mem_alloc.h");
    b.getInstallStep().dependOn(&install_vma_header.step);

    const tests = b.addTest(.{
        .root_module = vma_zig,
    });

    const run_tests = b.addRunArtifact(tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_tests.step);
}
