# Bun on Termux — Build system for C wrapper and shim
#
# Targets:
#   all       - Build shim and wrapper
#   install   - Install to ~/.bun/{bin,lib}
#   uninstall - Remove installed components
#   test      - Run the test suite
#   clean     - Remove build artifacts

BUN_PREFIX := $(if $(BUN_INSTALL),$(BUN_INSTALL),$(HOME)/.bun)
BUN_BIN_DIR = $(BUN_PREFIX)/bin
BUN_LIB_DIR = $(BUN_PREFIX)/lib
BUN_TMP_DIR = $(BUN_PREFIX)/tmp

# Compiler settings
CFLAGS = -Wall -Wextra -Werror=implicit-function-declaration \
         -Werror=format-security -O2

# Shim: must link against glibc (cross-compiled for glibc target)
GLIBC_ROOT ?= /data/data/com.termux/files/usr/glibc
GLIBC_INC = $(GLIBC_ROOT)/include
GLIBC_LIB = $(GLIBC_ROOT)/lib

SHIM_CC = clang --target=aarch64-linux-gnu
SHIM_CFLAGS = $(CFLAGS) -shared -fPIC -nostdlib

# Wrapper: native Termux compilation (bionic libc)
WRAPPER_CC = clang
WRAPPER_CFLAGS = $(CFLAGS)

# Build artifacts
SHIM_SO = bun-shim.so
WRAPPER_BIN = bun-termux

# atomic_install <src> <dest>: copy to a temp file beside dest, then rename over it.
# Every running Bun process (Claude Code sessions included) maps bun-termux and
# bun-shim.so; `cp` would rewrite the same inode under them and SIGSEGV them all.
# rename() swaps the inode: running processes keep the old file, new ones get this.
# If the copy fails (e.g. disk full), the temp file is deleted and make stops.
define atomic_install
	@tmp="$$(mktemp "$(dir $(2)).$(notdir $(2)).XXXXXX")" && \
		{ cp "$(1)" "$$tmp" && chmod 755 "$$tmp" && mv -f "$$tmp" "$(2)" || \
		{ $(RM) "$$tmp"; false; }; }
endef

all: $(SHIM_SO) $(WRAPPER_BIN)

$(SHIM_SO): src/shim.c
	@echo "  CC  $@ (glibc target)"
	@$(SHIM_CC) $(SHIM_CFLAGS) \
		-I$(GLIBC_INC) \
		-L$(GLIBC_LIB) \
		-Wl,-rpath,$(GLIBC_LIB) \
		-Wl,-rpath-link,$(GLIBC_LIB) \
		-o $@ $< \
		-l:libc.so.6 -l:libdl.so.2

$(WRAPPER_BIN): src/bun-termux.c
	@echo "  CC  $@ (native)"
	@$(WRAPPER_CC) $(WRAPPER_CFLAGS) -o $@ $<

install: all
	@echo "Installing to $(BUN_PREFIX)..."
	@mkdir -p $(BUN_BIN_DIR) $(BUN_LIB_DIR) $(BUN_TMP_DIR) $(BUN_TMP_DIR)/fake-root
	$(call atomic_install,$(WRAPPER_BIN),$(BUN_BIN_DIR)/$(WRAPPER_BIN))
	$(call atomic_install,$(SHIM_SO),$(BUN_LIB_DIR)/$(SHIM_SO))
	@echo "  Wrapper: $(BUN_BIN_DIR)/$(WRAPPER_BIN)"
	@echo "  Shim:    $(BUN_LIB_DIR)/$(SHIM_SO)"
	@echo "  Binary:  $(BUN_BIN_DIR)/buno"
	@echo "Installed."

uninstall:
	@echo "Uninstalling from $(BUN_PREFIX)..."
	@-rm -f "$(BUN_BIN_DIR)/$(WRAPPER_BIN)"
	@-rm -f "$(BUN_LIB_DIR)/$(SHIM_SO)"
	@echo "Uninstalled."

test: all install
	@bash tests/run-tests.sh

clean:
	@rm -f $(SHIM_SO) $(WRAPPER_BIN)
	@echo "Cleaned."

.PHONY: all install uninstall test clean
