#!/bin/bash
# ==============================================================================
# Need for Speed: SHIFT (macOS Apple Silicon) — GitHub Installer
# Usage:
#   Local:  ./install.sh [options]
#   GitHub: curl -fsSL https://raw.githubusercontent.com/UNIcorp-com/nfs-shift-macos/main/install.sh | bash -s -- [options]
# ==============================================================================
set -euo pipefail

APP_NAME="Need for Speed SHIFT.app"
REPO_SLUG="${NFS_REPO:-UNIcorp-com/nfs-shift-macos}"
REPO_REF="${NFS_REF:-main}"
MVK_VERSION="v1.2.10"
DXVK_VERSION="1.10.3"

GAME_DIR=""
INSTALL_DIR=""
INSTALL_BOTH=0
WINE_INSTALL=""
WINE_PREFIX=""
SHADOWS="2"
RESOLUTION=""
DO_SIGN=1

c_info() { printf '\033[1;34m[nfs-shift]\033[0m %s\n' "$*"; }
c_ok()   { printf '\033[1;32m[   ok   ]\033[0m %s\n' "$*"; }
c_warn() { printf '\033[1;33m[  warn  ]\033[0m %s\n' "$*"; }
c_err()  { printf '\033[1;31m[  fail  ]\033[0m %s\n' "$*" >&2; }

usage() {
    cat <<EOF
Need for Speed: SHIFT — macOS Apple Silicon Installer

Options:
  --game-dir <path>      Path to folder containing SHIFT.exe (auto-detected if omitted)
  --install-dir <path>   Where to install "$APP_NAME" (default: /Applications, fallback ~/Applications)
  --both                 Install and sync to both /Applications and ~/Applications
  --wine <path>          Path to 32-bit/WoW64 Wine installation (auto-detected if omitted)
  --prefix <path>        Path to Wine prefix (auto-detected if omitted)
  --shadows <0|1|2|3>    Shadow detail level: 0=Off, 1=Low, 2=Medium (default), 3=High
  --resolution <WxH>     Initial resolution (default: auto-detected below-notch logical size)
  --no-sign              Skip ad-hoc codesign
  -h, --help             Show this help

Environment overrides (for curl | bash):
  NFS_REPO="<user>/<repo>"   GitHub repository slug (default: $REPO_SLUG)
  NFS_REF="<branch|tag>"     Git ref to download (default: $REPO_REF)
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --game-dir)    GAME_DIR="$2"; shift 2 ;;
        --install-dir) INSTALL_DIR="$2"; shift 2 ;;
        --both)        INSTALL_BOTH=1; shift ;;
        --wine)        WINE_INSTALL="$2"; shift 2 ;;
        --prefix)      WINE_PREFIX="$2"; shift 2 ;;
        --shadows)     SHADOWS="$2"; shift 2 ;;
        --resolution)  RESOLUTION="$2"; shift 2 ;;
        --no-sign)     DO_SIGN=0; shift ;;
        -h|--help)     usage; exit 0 ;;
        *)             c_err "Unknown option: $1"; usage; exit 2 ;;
    esac
done

# 1. Platform & Toolchain Preflight
if [ "$(uname -s)" != "Darwin" ]; then
    c_err "macOS is required."
    exit 1
fi

if ! command -v clang >/dev/null 2>&1 || ! command -v lipo >/dev/null 2>&1; then
    c_err "Xcode Command Line Tools not found. Install them with:"
    echo "  xcode-select --install"
    exit 1
fi

if [ "$(uname -m)" = "arm64" ]; then
    if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
        c_err "Rosetta 2 is required for 32-bit/x86_64 Wine. Install it with:"
        echo "  softwareupdate --install-rosetta --agree-to-license"
        exit 1
    fi
fi

# 2. Resolve Source Tree (Local checkout OR remote GitHub tarball for curl | bash)
TMP_WORK="$(mktemp -d "${TMPDIR:-/tmp}/nfs-shift-install.XXXXXX")"
cleanup() { rm -rf "$TMP_WORK"; }
trap cleanup EXIT

SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/src/libmetal_shader_fix.m" ]; then
    SRC_ROOT="$SCRIPT_DIR"
else
    c_info "Fetching sources from github.com/${REPO_SLUG} (${REPO_REF})..."
    TAR_URL="https://github.com/${REPO_SLUG}/archive/refs/heads/${REPO_REF}.tar.gz"
    curl -fsSL "$TAR_URL" | tar -xz -C "$TMP_WORK"
    SRC_ROOT="$(find "$TMP_WORK" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    if [ -z "$SRC_ROOT" ] || [ ! -f "$SRC_ROOT/src/libmetal_shader_fix.m" ]; then
        c_err "Failed to unpack repository from $TAR_URL"
        exit 1
    fi
fi

# 3. Auto-detect Game Directory (optional at install time)
if [ -z "$GAME_DIR" ]; then
    for cand in \
        "$HOME/Games/NFS Shift/Need for Speed SHIFT" \
        "$HOME/Games/NFS Shift" \
        "$HOME/Games/Need for Speed SHIFT" \
        "$HOME/Documents/NFS Shift/Need for Speed SHIFT" \
        "$HOME/Documents/NFS Shift"; do
        if [ -f "$cand/SHIFT.exe" ]; then
            GAME_DIR="$cand"
            break
        fi
    done
fi

if [ -n "$GAME_DIR" ] && [ -f "$GAME_DIR/SHIFT.exe" ]; then
    c_ok "Found game directory: $GAME_DIR"
else
    c_warn "SHIFT.exe not found yet (wrapper will auto-detect at launch from ~/Games/NFS Shift/Need for Speed SHIFT)."
fi

# 4. Auto-detect Below-Notch Display Resolution if not specified
if [ -z "$RESOLUTION" ]; then
    DETECTED_RES="$(swift -e '
import AppKit
if let s = NSScreen.main {
    let w = Int(s.frame.width)
    var h = Int(s.frame.height)
    if #available(macOS 12.0, *) { h -= Int(s.safeAreaInsets.top) }
    // Prefer 1470x918 on 1470x924 (13.6" MacBook Air 16:10) for exact D3D9 aspect ratio
    if w == 1470 && h >= 918 && h <= 926 { h = 918 }
    print("\(w)x\(h)")
}
' 2>/dev/null || true)"
    RESOLUTION="${DETECTED_RES:-1470x918}"
fi
RES_W="${RESOLUTION%x*}"
RES_H="${RESOLUTION#*x}"
c_info "Target resolution: ${RES_W}x${RES_H}, shadows: level ${SHADOWS}"

# 5. Compile Universal Interposer (x86_64 + arm64)
c_info "Compiling universal libmetal_shader_fix.dylib (x86_64 + arm64)..."
BUILD_DYLIB="$TMP_WORK/libmetal_shader_fix.dylib"
clang -arch x86_64 -arch arm64 -dynamiclib -O2 -fobjc-arc \
    -framework Foundation -framework AppKit -framework Metal -framework QuartzCore \
    -install_name @rpath/libmetal_shader_fix.dylib \
    "$SRC_ROOT/src/libmetal_shader_fix.m" -o "$BUILD_DYLIB"
c_ok "Compiled $(lipo -info "$BUILD_DYLIB" | sed 's/.*are: //')"

# 6. Locate or Fetch libMoltenVK.dylib
find_moltenvk() {
    local cands=(
        "/Applications/$APP_NAME/Contents/Frameworks/libMoltenVK.dylib"
        "$HOME/Applications/$APP_NAME/Contents/Frameworks/libMoltenVK.dylib"
        "/opt/homebrew/lib/libMoltenVK.dylib"
        "/usr/local/lib/libMoltenVK.dylib"
        "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/lib64/libMoltenVK.dylib"
    )
    if [ -n "$WINE_INSTALL" ]; then
        cands=("$WINE_INSTALL/lib/libMoltenVK.dylib" "${cands[@]}")
    fi
    for p in "${cands[@]}"; do
        if [ -f "$p" ]; then
            echo "$p"
            return 0
        fi
    done
    for p in "$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/wine_installations"/*/lib/libMoltenVK.dylib \
             "$HOME/Library/Application Support/com.gamemac.www/wine-engine/downloads"/MoltenVK-*/external/libMoltenVK.dylib; do
        if [ -f "$p" ]; then
            echo "$p"
            return 0
        fi
    done
    return 1
}

MVK_SRC=""
if MVK_SRC="$(find_moltenvk)"; then
    c_ok "Using local MoltenVK: $MVK_SRC"
else
    c_info "Downloading MoltenVK ${MVK_VERSION} from KhronosGroup/MoltenVK..."
    MVK_URL="https://github.com/KhronosGroup/MoltenVK/releases/download/${MVK_VERSION}/MoltenVK-macos.tar"
    mkdir -p "$TMP_WORK/mvk"
    if curl -fsSL "$MVK_URL" | tar -x -C "$TMP_WORK/mvk"; then
        MVK_SRC="$(find "$TMP_WORK/mvk" -name "libMoltenVK.dylib" | head -n 1 || true)"
    fi
    if [ -n "$MVK_SRC" ] && [ -f "$MVK_SRC" ]; then
        c_ok "Downloaded MoltenVK ${MVK_VERSION}"
    else
        c_warn "Could not auto-fetch MoltenVK; wrapper will rely on Wine's built-in libMoltenVK.dylib."
    fi
fi

# 7. Stage DXVK d3d9.dll into Game Dir if Missing
if [ -n "$GAME_DIR" ] && [ -d "$GAME_DIR" ] && [ ! -f "$GAME_DIR/d3d9.dll" ]; then
    DXVK_LOCAL="$HOME/Library/Application Support/com.gamemac.www/wine-engine/downloads/dxvk-${DXVK_VERSION}/wine/i386-windows/d3d9.dll"
    if [ -f "$DXVK_LOCAL" ]; then
        cp -f "$DXVK_LOCAL" "$GAME_DIR/d3d9.dll"
        c_ok "Staged local DXVK d3d9.dll into $GAME_DIR"
    else
        c_info "Downloading DXVK ${DXVK_VERSION} (x32/d3d9.dll)..."
        DXVK_URL="https://github.com/doitsujin/dxvk/releases/download/v${DXVK_VERSION}/dxvk-${DXVK_VERSION}.tar.gz"
        mkdir -p "$TMP_WORK/dxvk"
        if curl -fsSL "$DXVK_URL" | tar -xz -C "$TMP_WORK/dxvk"; then
            D3D9_BIN="$(find "$TMP_WORK/dxvk" -path "*/x32/d3d9.dll" | head -n 1 || true)"
            if [ -n "$D3D9_BIN" ] && [ -f "$D3D9_BIN" ]; then
                cp -f "$D3D9_BIN" "$GAME_DIR/d3d9.dll"
                c_ok "Installed DXVK ${DXVK_VERSION} d3d9.dll"
            fi
        else
            c_warn "Failed to download DXVK ${DXVK_VERSION}; copy 32-bit d3d9.dll into $GAME_DIR manually."
        fi
    fi
fi

# 8. Prepare App Icon (.icns) — extract directly from user's SHIFT.exe (zero copyrighted art in repo)
ICON_OUT="$TMP_WORK/NeedForSpeedShift.icns"
if [ -n "$GAME_DIR" ] && [ -f "$GAME_DIR/SHIFT.exe" ] && command -v python3 >/dev/null 2>&1; then
    if python3 "$SRC_ROOT/scripts/extract_icon.py" "$GAME_DIR/SHIFT.exe" "$ICON_OUT" 2>/dev/null; then
        c_ok "Extracted app icon from SHIFT.exe"
    fi
fi
if [ ! -f "$ICON_OUT" ]; then
    for existing_icns in \
        "/Applications/$APP_NAME/Contents/Resources/NeedForSpeedShift.icns" \
        "$HOME/Applications/$APP_NAME/Contents/Resources/NeedForSpeedShift.icns" \
        "$SRC_ROOT/assets/NeedForSpeedShift.icns"; do
        if [ -f "$existing_icns" ]; then
            cp -f "$existing_icns" "$ICON_OUT"
            break
        fi
    done
fi

# 9. Determine Target Install Locations
TARGETS=()
if [ "$INSTALL_BOTH" -eq 1 ]; then
    TARGETS=("/Applications" "$HOME/Applications")
elif [ -n "$INSTALL_DIR" ]; then
    TARGETS=("$INSTALL_DIR")
else
    if [ -w "/Applications" ]; then
        TARGETS=("/Applications")
    else
        TARGETS=("$HOME/Applications")
    fi
fi

# 10. Assemble, Sync, and Sign Bundle(s)
install_bundle() {
    local dest_root="$1"
    local app="$dest_root/$APP_NAME"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"

    cp -f "$SRC_ROOT/assets/Info.plist" "$app/Contents/Info.plist"
    cp -f "$SRC_ROOT/assets/PkgInfo" "$app/Contents/PkgInfo"
    cp -f "$SRC_ROOT/scripts/launcher.sh" "$app/Contents/MacOS/Need for Speed SHIFT"
    cp -f "$BUILD_DYLIB" "$app/Contents/Frameworks/libmetal_shader_fix.dylib"
    chmod 755 "$app/Contents/MacOS/Need for Speed SHIFT" "$app/Contents/Frameworks/libmetal_shader_fix.dylib"

    if [ -n "$MVK_SRC" ] && [ -f "$MVK_SRC" ]; then
        # Avoid copying onto self when reinstalling in-place
        if [ "$(cd "$(dirname "$MVK_SRC")" && pwd)/$(basename "$MVK_SRC")" != "$app/Contents/Frameworks/libMoltenVK.dylib" ]; then
            cp -f "$MVK_SRC" "$app/Contents/Frameworks/libMoltenVK.dylib"
            chmod 755 "$app/Contents/Frameworks/libMoltenVK.dylib"
        fi
    fi

    if [ -f "$ICON_OUT" ]; then
        cp -f "$ICON_OUT" "$app/Contents/Resources/NeedForSpeedShift.icns"
    fi

    # Write wrapper.env with resolved defaults / explicit overrides
    cat <<EOF > "$app/Contents/Resources/wrapper.env"
NFS_WIDTH="${RES_W}"
NFS_HEIGHT="${RES_H}"
NFS_SHADOWS="${SHADOWS}"
EOF
    [ -n "$GAME_DIR" ]     && printf 'GAME_DIR=%q\n' "$GAME_DIR" >> "$app/Contents/Resources/wrapper.env"
    [ -n "$WINE_INSTALL" ] && printf 'WINE_INSTALL=%q\n' "$WINE_INSTALL" >> "$app/Contents/Resources/wrapper.env"
    [ -n "$WINE_PREFIX" ]  && printf 'WINE_PREFIX=%q\n' "$WINE_PREFIX" >> "$app/Contents/Resources/wrapper.env"

    rm -f "$app/Contents/Frameworks/libMoltenVK.dylib.corrupted"
    xattr -cr "$app" 2>/dev/null || true

    if [ "$DO_SIGN" -eq 1 ]; then
        codesign --force --sign - "$app/Contents/Frameworks/libmetal_shader_fix.dylib" >/dev/null 2>&1
        if [ -f "$app/Contents/Frameworks/libMoltenVK.dylib" ]; then
            codesign --force --sign - "$app/Contents/Frameworks/libMoltenVK.dylib" >/dev/null 2>&1
        fi
        codesign --force --deep --sign - "$app" >/dev/null 2>&1
        codesign --verify --deep --strict "$app"
        c_ok "Installed & signed: $app"
    else
        c_ok "Installed (unsigned): $app"
    fi
}

for t in "${TARGETS[@]}"; do
    install_bundle "$t"
done

# 11. Update existing graphicsconfig.xml shadow/windowed/vsync settings non-destructively
for xml in \
    "${GAME_DIR:-/nonexistent}/graphicsconfig.xml" \
    "$HOME/Documents/NFS SHIFT/graphicsconfig.xml" \
    "${WINE_PREFIX:-$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/base_containers/3}/drive_c/users/steamuser/Documents/NFS SHIFT/graphicsconfig.xml"; do
    if [ -f "$xml" ]; then
        sed -i '' \
            -e 's/windowed="0"/windowed="1"/g' \
            -e 's/vsync="1"/vsync="0"/g' \
            -e "s/shadowdetaillevel=\"[0-9]\"/shadowdetaillevel=\"${SHADOWS}\"/g" \
            "$xml" 2>/dev/null || true
    fi
done

printf '\n'
c_ok "Done. Launch \"Need for Speed SHIFT\" from ${TARGETS[0]} (or: open \"${TARGETS[0]}/$APP_NAME\")."
