NIM ?= nim
BUILD_DIR := build
BIN := $(BUILD_DIR)/stratagrid

.PHONY: all build test demo bench clean

all: build

build:
	@mkdir -p $(BUILD_DIR)
	$(NIM) c -d:release --opt:speed --hints:off -o:$(BIN) src/stratagrid.nim

test:
	@mkdir -p $(BUILD_DIR)
	$(NIM) c -r --hints:off -o:$(BUILD_DIR)/test_stratagrid tests/test_stratagrid.nim

demo: build
	./$(BIN) --demo --sim --width 96 --height 26

bench: build
	./$(BIN) --bench

clean:
	rm -rf $(BUILD_DIR) nimcache
