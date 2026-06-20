.DEFAULT_GOAL := build

ZIG ?= zig
ZIG_GLOBAL_CACHE_DIR ?= $(CURDIR)/.zig-global-cache
ZIG_LOCAL_CACHE_DIR ?= $(CURDIR)/.zig-cache

export ZIG_GLOBAL_CACHE_DIR
export ZIG_LOCAL_CACHE_DIR

.PHONY: build run proxy dump test check fmt clean

build:
	$(ZIG) build -Doptimize=ReleaseFast -Dcpu=native

run:
	$(ZIG) build run -- $(ARGS)

proxy:
	$(ZIG) build proxy -- $(ARGS)

dump:
	$(ZIG) build dump -- $(ARGS)

test:
	$(ZIG) build test

check:
	$(ZIG) build check

fmt:
	$(ZIG) fmt build.zig src

clean:
	rm -rf zig-out .zig-cache .zig-global-cache
