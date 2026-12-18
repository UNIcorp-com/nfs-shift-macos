#!/bin/bash
# ==============================================================================
# Need for Speed: SHIFT — Native macOS Apple Silicon Wrapper
# ==============================================================================

# 0. Elevate file descriptor limit
ulimit -n 65536 2>/dev/null || ulimit -n 10240 2>/dev/null || true

# 1. Resolve Bundle Directory & Optional Local Overrides
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
CONF_FILE="$APP_DIR/Contents/Resources/wrapper.env"
if [ -f "$CONF_FILE" ]; then
    # shellcheck disable=SC1090
    source "$CONF_FILE"
fi

# 2. Resolve Game Directory
POSSIBLE_GAME_PATHS=(
    "$HOME/Games/NFS Shift/Need for Speed SHIFT"
    "$HOME/Games/NFS Shift"
    "$HOME/Games/Need for Speed SHIFT"
    "$HOME/Documents/NFS Shift/Need for Speed SHIFT"
    "$HOME/Documents/NFS Shift"
)

if [ -n "${GAME_DIR:-}" ] && [ -f "$GAME_DIR/SHIFT.exe" ]; then
    : # Caller/config provided valid GAME_DIR
elif [ -f "$SCRIPT_DIR/SHIFT.exe" ]; then
    GAME_DIR="$SCRIPT_DIR"
else
    GAME_DIR=""
    for p in "${POSSIBLE_GAME_PATHS[@]}"; do
        if [ -f "$p/SHIFT.exe" ]; then
            GAME_DIR="$p"
            break
        fi
    done
fi

if [ -z "$GAME_DIR" ]; then
    osascript -e 'display dialog "SHIFT.exe not found.\n\nPlace Need for Speed SHIFT in ~/Games/NFS Shift/Need for Speed SHIFT or pass --game-dir to install.sh." buttons {"OK"} default button "OK" with icon stop with title "Need for Speed: SHIFT"'
    exit 1
fi
GAME_EXE="SHIFT.exe"

# 3. Resolve Wine Installation (Requires 32-bit WoW64 / i386-windows support)
POSSIBLE_WINE_INSTALLS=(
    "$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/wine_installations/10000073"
    "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver"
    "$HOME/Applications/CrossOver.app/Contents/SharedSupport/CrossOver"
    "$HOME/Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine"
    "/Applications/Wine Crossover.app/Contents/Resources/wine"
    "/Applications/Wine Staging.app/Contents/Resources/wine"
    "/Applications/Wine Stable.app/Contents/Resources/wine"
    "/opt/homebrew"
    "/usr/local"
)

is_valid_wine() {
    local w="$1"
    [ -x "$w/bin/wine" ] && { [ -d "$w/lib/wine/i386-windows" ] || [ -d "$w/lib/wine/x86_64-unix" ]; }
}

if [ -n "${WINE_INSTALL:-}" ] && is_valid_wine "$WINE_INSTALL"; then
    : # Caller/config provided valid WINE_INSTALL
else
    WINE_INSTALL=""
    for w in "${POSSIBLE_WINE_INSTALLS[@]}"; do
        if is_valid_wine "$w"; then
            WINE_INSTALL="$w"
            break
        fi
    done

    if [ -z "$WINE_INSTALL" ]; then
        for w in "$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/wine_installations"/* \
                 "$HOME/Library/Application Support/Kegworks/Engines"/*/wswine.bundle; do
            if [ -d "$w" ] && is_valid_wine "$w"; then
                WINE_INSTALL="$w"
                break
            fi
        done
    fi
fi

if [ -z "$WINE_INSTALL" ]; then
    osascript -e 'display dialog "No compatible 32-bit/WoW64 Wine installation found.\nInstall Wine Crossover / GameMac / CrossOver and re-run install.sh --wine <path>." buttons {"OK"} default button "OK" with icon stop with title "Need for Speed: SHIFT"'
    exit 1
fi

WINE_EXE="$WINE_INSTALL/bin/wine"
WINE_SERVER="$WINE_INSTALL/bin/wineserver"
WINE_LIB="$WINE_INSTALL/lib"

# 4. Resolve Wine Prefix
POSSIBLE_WINE_PREFIXES=(
    "$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/base_containers/3"
    "$HOME/Library/Application Support/NeedForSpeedShift/prefix"
    "$HOME/Library/Application Support/com.gamemac.www/wine-engine/containers/base_containers/1"
)

if [ -n "${WINE_PREFIX:-}" ] && [ -d "$WINE_PREFIX/drive_c" ]; then
    :
elif [ -n "${WINEPREFIX:-}" ] && [ -d "$WINEPREFIX/drive_c" ]; then
    WINE_PREFIX="$WINEPREFIX"
else
    WINE_PREFIX=""
    for p in "${POSSIBLE_WINE_PREFIXES[@]}"; do
        if [ -d "$p/drive_c" ]; then
            WINE_PREFIX="$p"
            break
        fi
    done
fi

if [ -z "$WINE_PREFIX" ]; then
    WINE_PREFIX="$HOME/Library/Application Support/NeedForSpeedShift/prefix"
    mkdir -p "$WINE_PREFIX"
fi

# 5. Clean Process Lifecycle Shutdown
if [ -x "$WINE_SERVER" ]; then
    env -u DYLD_INSERT_LIBRARIES WINEPREFIX="$WINE_PREFIX" "$WINE_SERVER" -k 2>/dev/null || true
    env -u DYLD_INSERT_LIBRARIES WINEPREFIX="$WINE_PREFIX" "$WINE_SERVER" -w 2>/dev/null || true
fi
pkill -9 -f 'winedevic[e]\.exe' 2>/dev/null || true
pkill -9 -f 'service[s]\.exe' 2>/dev/null || true
pkill -9 -f 'wineboo[t]\.exe' 2>/dev/null || true
pkill -9 -f 'SHIF[T]\.exe' 2>/dev/null || true
killall -9 wineserver wine 2>/dev/null || true
sleep 0.3

# 6. Resolve MoltenVK & Metal/SSE2 Fix Dylib
if [ -n "${MOLTENVK_PATH:-}" ] && [ -f "$MOLTENVK_PATH" ]; then
    :
else
    MOLTENVK_CANDIDATES=(
        "$APP_DIR/Contents/Frameworks/libMoltenVK.dylib"
        "/Applications/Need for Speed SHIFT.app/Contents/Frameworks/libMoltenVK.dylib"
        "$HOME/Applications/Need for Speed SHIFT.app/Contents/Frameworks/libMoltenVK.dylib"
        "$WINE_LIB/libMoltenVK.dylib"
        "/opt/homebrew/lib/libMoltenVK.dylib"
        "/usr/local/lib/libMoltenVK.dylib"
    )
    MOLTENVK_PATH=""
    for mvk in "${MOLTENVK_CANDIDATES[@]}"; do
        if [ -f "$mvk" ]; then
            MOLTENVK_PATH="$mvk"
            break
        fi
    done
fi

if [ -n "${FIX_DYLIB:-}" ] && [ -f "$FIX_DYLIB" ]; then
    :
else
    FIX_DYLIB_CANDIDATES=(
        "$APP_DIR/Contents/Frameworks/libmetal_shader_fix.dylib"
        "/Applications/Need for Speed SHIFT.app/Contents/Frameworks/libmetal_shader_fix.dylib"
        "$HOME/Applications/Need for Speed SHIFT.app/Contents/Frameworks/libmetal_shader_fix.dylib"
    )
    FIX_DYLIB=""
    for fix in "${FIX_DYLIB_CANDIDATES[@]}"; do
        if [ -f "$fix" ]; then
            FIX_DYLIB="$fix"
            break
        fi
    done
fi

# 7. Dependency Staging (non-destructive: only copies if missing)
copy_if_missing() {
    local src="$1" dst="$2"
    if [ -f "$src" ] && [ ! -f "$dst" ]; then
        cp -f "$src" "$dst" 2>/dev/null || true
    fi
}

PHYSX_SRC="$WINE_PREFIX/drive_c/Program Files (x86)/NVIDIA Corporation/PhysX/Common"
PHYSX_ENGINE="$WINE_PREFIX/drive_c/Program Files (x86)/NVIDIA Corporation/PhysX/Engine/v2.8.1"
copy_if_missing "$PHYSX_SRC/PhysXLoader.dll" "$GAME_DIR/PhysXLoader.dll"
copy_if_missing "$PHYSX_SRC/PhysXDevice.dll" "$GAME_DIR/PhysXDevice.dll"
copy_if_missing "$PHYSX_ENGINE/PhysXCore.dll" "$GAME_DIR/PhysXCore.dll"
copy_if_missing "$PHYSX_ENGINE/PhysXCooking.dll" "$GAME_DIR/PhysXCooking.dll"

DXVK_SRC="$HOME/Library/Application Support/com.gamemac.www/wine-engine/downloads/dxvk-1.10.3/wine/i386-windows"
copy_if_missing "$DXVK_SRC/d3d9.dll" "$GAME_DIR/d3d9.dll"

for d in "$HOME/Library/Application Support/com.gamemac.www/wine-engine/dependencies/shared"/base-*/temp/base/syswow64; do
    if [ -d "$d" ]; then
        for dll in d3d9.dll d3dx9_41.dll d3dx9_31.dll d3dcompiler_41.dll d3dcompiler_43.dll; do
            copy_if_missing "$d/$dll" "$GAME_DIR/$dll"
        done
        break
    fi
done

# 8. Stage Tuned dxvk.conf
cat << 'EOF_DXVK' > "$GAME_DIR/dxvk.conf" 2>/dev/null || true
d3d9.customVendorId = 10de
d3d9.customDeviceId = 1080
d3d9.customDeviceDesc = "NVIDIA GeForce GTX 580"
d3d9.deferSurfaceCreation = True
d3d9.lenientClear = True
d3d9.deviceLossOnFocusLoss = False
d3d9.countLosableResources = False
d3d9.forceSamplerTypeSpecConstants = False
d3d9.evictManagedOnUnlock = True
d3d9.floatEmulation = Strict
d3d9.strictPow = True
d3d9.maxAvailableMemory = 2048
d3d9.samplerAnisotropy = 4
d3d9.maxFrameRate = 60
d3d9.maxFrameLatency = 3
d3d9.presentInterval = 0
dxvk.enableStateCache = True
dxvk.numCompilerThreads = 2
# dxvk.hud = fps
EOF_DXVK

# 9. Stage graphicsconfig.xml (preserves existing saves/tuning; enforces windowed=1 & vsync=0)
DEFAULT_W="${NFS_WIDTH:-1470}"
DEFAULT_H="${NFS_HEIGHT:-918}"
DEFAULT_SHADOWS="${NFS_SHADOWS:-2}"

write_gfx_xml() {
    local target_dir="$1"
    mkdir -p "$target_dir" 2>/dev/null || true
    if [ -f "$target_dir/graphicsconfig.xml" ]; then
        sed -i '' -e 's/windowed="0"/windowed="1"/g' -e 's/vsync="1"/vsync="0"/g' "$target_dir/graphicsconfig.xml" 2>/dev/null || true
        return 0
    fi
    cat << EOF_GFX > "$target_dir/graphicsconfig.xml" 2>/dev/null || true
<?xml version="1.0" ?>
<Reflection>
    <class name="BRTTIRefCount" base="root class" />
    <class name="BPersistent" base="BRTTIRefCount">
        <prop name="Name" type="String" />
    </class>
    <class name="GraphicConfigData" base="BPersistent">
        <prop name="Mode" type="Fct" />
        <prop name="Vsync" type="Fct" />
        <prop name="Windowed" type="Fct" />
        <prop name="TextureFilter" type="Fct" />
        <prop name="TextureResolution" type="Fct" />
        <prop name="Brightness" type="Fct" />
        <prop name="CarDetailLevel" type="Fct" />
        <prop name="TrackDetailLevel" type="Fct" />
        <prop name="ShadowDetailLevel" type="Fct" />
        <prop name="MotionblurLevel" type="Fct" />
        <prop name="EffectsDetailLevel" type="Fct" />
    </class>
    <data class="GraphicConfigData" id="0xBBF320">
        <prop name="Name" data="" />
        <prop name="Mode" adapter="0" width="${DEFAULT_W}" height="${DEFAULT_H}" antialias="0" refresh="60" />
        <prop name="Vsync" vsync="0" />
        <prop name="Windowed" windowed="1" />
        <prop name="TextureFilter" texturefilter="2" />
        <prop name="TextureResolution" textureresolution="2" />
        <prop name="Brightness" brightness="10" />
        <prop name="CarDetailLevel" cardetaillevel="1" />
        <prop name="TrackDetailLevel" trackdetaillevel="1" />
        <prop name="ShadowDetailLevel" shadowdetaillevel="${DEFAULT_SHADOWS}" />
        <prop name="MotionblurLevel" motionblurLevel="0" />
        <prop name="EffectsDetailLevel" effectsdetaillevel="0" />
    </data>
</Reflection>
EOF_GFX
}

write_gfx_xml "$WINE_PREFIX/drive_c/users/steamuser/Documents/NFS SHIFT"
write_gfx_xml "$WINE_PREFIX/drive_c/users/$USER/Documents/NFS SHIFT"
write_gfx_xml "$HOME/Documents/NFS SHIFT"
write_gfx_xml "$GAME_DIR"

# 10. Runtime Environment Configuration
export WINEARCH="win64"
export WINEPREFIX="$WINE_PREFIX"
export WINE_LARGE_ADDRESS_AWARE=1
export DYLD_FALLBACK_LIBRARY_PATH="$WINE_LIB:$WINE_LIB/wine/x86_64-unix:${DYLD_FALLBACK_LIBRARY_PATH:-/usr/lib}"

if [ -n "$MOLTENVK_PATH" ]; then
    export WINE_SONAME_LIBVULKAN="$MOLTENVK_PATH"
fi

if [ -n "$FIX_DYLIB" ]; then
    export DYLD_INSERT_LIBRARIES="$FIX_DYLIB"
fi

export WINEDLLOVERRIDES="d3d9=n,b;d3dx9_41=n,b;d3dx9_31=n,b;d3dcompiler_41=n,b;d3dcompiler_43=n,b;openal32=n,b;xinput1_3=n,b;dinput8=b;mscoree=n,b;winevulkan=b;vulkan-1=b"
unset WINE_CPU_TOPOLOGY
export WINEMSYNC=1
export WINEESYNC=0
export WINEFSYNC=0
export WINEDEBUG="${WINEDEBUG:--all}"
export DXVK_LOG_LEVEL="${DXVK_LOG_LEVEL:-error}"

export MVK_CONFIG_SHOULD_MAXIMIZE_CONCURRENT_COMPILATION=1
export MVK_CONFIG_FAST_MATH_ENABLED=0
export MVK_CONFIG_USE_COMMAND_POOLING=1
export MVK_CONFIG_PREFILL_METAL_COMMAND_BUFFERS=0
export MVK_CONFIG_ALLOW_METAL_EVENTS=0
export MVK_CONFIG_LOG_LEVEL="${MVK_CONFIG_LOG_LEVEL:-0}"

# 11. Launch Game
cd "$GAME_DIR"
exec "$WINE_EXE" "$GAME_EXE" -loose "$@"
