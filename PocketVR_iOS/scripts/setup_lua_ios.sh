#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CLUA_DIR="$ROOT_DIR/Vendor/CLua/Sources/CLua"
SRC_DIR="$CLUA_DIR/src"
INC_DIR="$CLUA_DIR/include"

if [ -f "$SRC_DIR/lua.c" ] || [ -f "$SRC_DIR/lapi.c" ]; then
    echo "Lua 5.4 sources already present."
else
    TMP_TGZ="$(mktemp /tmp/lua-5.4.7.XXXXXX.tar.gz)"
    TMP_EXT="$(mktemp -d /tmp/lua-src.XXXXXX)"
    echo "Downloading Lua 5.4.7 C sources..."
    curl -fsSL "https://www.lua.org/ftp/lua-5.4.7.tar.gz" -o "$TMP_TGZ"
    tar -xzf "$TMP_TGZ" -C "$TMP_EXT"
    mkdir -p "$SRC_DIR"
    cp "$TMP_EXT"/lua-5.4.7/src/* "$SRC_DIR/"
    rm -rf "$TMP_TGZ" "$TMP_EXT"
fi

# Remove standalone CLI files so Xcode library compiles cleanly
rm -f "$SRC_DIR/lua.c" "$SRC_DIR/luac.c" "$SRC_DIR/onelua.c"

# Copy headers into include/ so CLua umbrella header sees them directly
for hdr in lua.h luaconf.h lualib.h lauxlib.h; do
    cp "$SRC_DIR/$hdr" "$INC_DIR/$hdr"
done

# Patch loslib.c for iOS SDK compatibility ('system()' and 'tmpnam()' unavailable/deprecated on iOS)
python3 - "$SRC_DIR/loslib.c" <<'PY'
import sys
path = sys.argv[1]
txt = open(path, "r", encoding="utf-8").read()
marker = "/* POCKETVR_IOS_SYSTEM_PATCH */"
if marker not in txt:
    patch = """/* POCKETVR_IOS_SYSTEM_PATCH */
#ifdef __APPLE__
#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#include <unistd.h>
#define system(cmd) (-1)
#ifndef LUA_TMPNAMBUFSIZE
#define LUA_TMPNAMBUFSIZE 64
#endif
#define lua_tmpnam(b,e) { strcpy(b, "/tmp/lua_XXXXXX"); int _pvr_fd = mkstemp(b); if (_pvr_fd != -1) close(_pvr_fd); e = (_pvr_fd == -1); }
#endif
#endif
"""
    txt = txt.replace("#include <stdlib.h>", "#include <stdlib.h>\n" + patch, 1)
    open(path, "w", encoding="utf-8").write(txt)
    print("Patched loslib.c for iOS SDK system() and tmpnam() compatibility.")
PY

echo "CLua 5.4.7 ready at $CLUA_DIR"
