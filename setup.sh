#!/data/data/com.termux/files/usr/bin/bash
# Bun on Termux Setup Script
# Builds C components and installs working Bun with userland exec

set -e

echo "Setting up Bun on Termux"
echo "========================"

# Check prerequisites
echo "Checking prerequisites..."
command -v git >/dev/null || { echo "ERROR: git not found. Run: pkg install git"; exit 1; }
command -v clang >/dev/null || { echo "ERROR: clang not found. Run: pkg install clang"; exit 1; }

# glibc-runner (ld.so, libs and headers under $PREFIX/glibc) comes from the
# glibc repository. termux-pacman ships it in [gpkg]; the default apt Termux
# (F-Droid / GitHub builds) gets it from the glibc-repo package.
if command -v pacman >/dev/null && [ "${TERMUX_MAIN_PACKAGE_FORMAT:-}" = "pacman" ]; then
    PKG_MANAGER=pacman
elif command -v apt-get >/dev/null; then
    PKG_MANAGER=apt
elif command -v pacman >/dev/null; then
    PKG_MANAGER=pacman
else
    echo "ERROR: neither apt nor pacman found; is this Termux?"
    exit 1
fi

if ! command -v grun >/dev/null || [ ! -d "/data/data/com.termux/files/usr/glibc/include" ]; then
    echo "Installing glibc-runner ($PKG_MANAGER)..."
    if [ "$PKG_MANAGER" = pacman ]; then
        pacman -S glibc-runner --noconfirm --needed
    else
        pkg install -y glibc-repo && pkg install -y glibc-runner
    fi || {
        echo "ERROR: Failed to install glibc-runner."
        echo "  apt:    pkg install glibc-repo && pkg install glibc-runner"
        echo "  pacman: pacman -S glibc-runner"
        exit 1
    }
    echo "OK: glibc-runner installed"
else
    echo "OK: glibc-runner already installed"
fi

# Verify glibc headers are available (the shim is built against them)
if [ ! -d "/data/data/com.termux/files/usr/glibc/include" ]; then
    echo "ERROR: glibc headers not found in \$PREFIX/glibc/include."
    echo "  Reinstall glibc-runner (it depends on glibc, which ships them)."
    exit 1
fi

# install_atomic <src> <dest> [mode]: copy beside dest, then rename over it.
# Running Bun processes map bun-termux, bun-shim.so and buno, and bash reads a
# running wrapper script as it goes; overwriting any of them in place (cp)
# crashes those processes.
install_atomic() {
    local src="$1" dest="$2" tmp
    # Write through a symlink (e.g. bunx -> bunx-minimal) as cp did, not over it.
    [ -L "$dest" ] && dest="$(readlink -f "$dest")"
    tmp="$(mktemp "$(dirname "$dest")/.$(basename "$dest").XXXXXX")"
    # On failure, delete the temp file and return non-zero.
    cp "$src" "$tmp" && chmod "${3:-755}" "$tmp" && mv -f "$tmp" "$dest" ||
        { rm -f "$tmp"; return 1; }
}

# Create directories
echo "Creating directories..."
mkdir -p ~/.bun/bin ~/.bun/lib ~/.bun/tmp/fake-root
mkdir -p ~/.config

# Build C components
echo "Building C components..."
if make all; then
    echo "OK: C components built"
else
    echo "ERROR: Build failed. Check clang and glibc installation."
    exit 1
fi

# Install C components
echo "Installing C components..."
install_atomic bun-termux ~/.bun/bin/bun-termux
install_atomic bun-shim.so ~/.bun/lib/bun-shim.so

# Copy binaries
echo "Installing Bun components..."
copied=0
for f in binaries/*; do
    [ -f "$f" ] || continue
    # Keep an installed Bun runtime: re-running setup would otherwise replace a
    # newer buno (e.g. from install-bun-termux --bun-version) with the bundled one.
    if [ "$(basename "$f")" = buno ] && [ -x ~/.bun/bin/buno ]; then
        echo "  keeping installed buno (delete ~/.bun/bin/buno to reinstall the bundled one)"
        continue
    fi
    install_atomic "$f" ~/.bun/bin/"$(basename "$f")"
    copied=1
done
[ "$copied" = 1 ] || echo "  (no binaries to copy)"

# Copy wrappers
install_atomic wrappers/bun ~/.bun/bin/bun-minimal
install_atomic wrappers/bunx ~/.bun/bin/bunx

# Create bun symlink if needed
if [ ! -L ~/.bun/bin/bun ] || [ "$(readlink ~/.bun/bin/bun)" != "bun-minimal" ]; then
    ln -sf bun-minimal ~/.bun/bin/bun
fi

# Copy configuration
install_atomic config/bunfig.toml ~/.bun/bin/bunfig.toml 644

# Keep env-preload.js as legacy fallback
if [ -f wrappers/env-preload.js ]; then
    install_atomic wrappers/env-preload.js ~/.bun/bin/env-preload.js 644
fi

# Add to PATH if not already there. Check ~/.bashrc as well as $PATH: a
# non-interactive run (ssh, a second run of this script) has no ~/.bashrc PATH
# and appended the line again each time.
if ! echo "$PATH" | grep -q "$HOME/.bun/bin" && ! grep -qs '.bun/bin' ~/.bashrc; then
    echo "Adding to PATH..."
    echo 'export PATH="$HOME/.bun/bin:$PATH"' >> ~/.bashrc
    echo "  Run 'source ~/.bashrc' or restart your shell"
fi

# Test installation
echo "Testing installation..."
export PATH="$HOME/.bun/bin:$PATH"
if ~/.bun/bin/bun --version >/dev/null 2>&1; then
    echo "OK: Bun installation successful"
    echo "  Version: $(~/.bun/bin/bun --version)"
else
    echo "ERROR: Installation may have issues"
    echo "  Try: ~/.bun/bin/bun-termux --version"
fi

# Test C wrapper directly
if ~/.bun/bin/bun-termux --version >/dev/null 2>&1; then
    echo "OK: C wrapper working"
else
    echo "WARN: C wrapper test failed; see docs/TROUBLESHOOTING.md"
fi

echo
echo "Setup complete"
echo "  Run 'bash tests/run-tests.sh' to test all functionality"
echo "  See README.md for usage and troubleshooting"
