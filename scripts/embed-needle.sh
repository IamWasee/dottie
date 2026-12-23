#!/bin/bash
# =============================================================================
# embed-needle.sh — puts Cactus Needle inside Dottie.app
#
# Runs as an Xcode build phase of the app target. Downloads a pinned engine
# and weights of Needle 3 and Whistle (Apache-2.0, Cactus Compute,
# https://github.com/cactus-compute/needle) from Hugging Face, checks each
# file's SHA-256, and puts:
#
#   Contents/Frameworks/libneedle3.dylib      the engine, arm64 + x86_64
#   Contents/Resources/Needle/needle3.cact    tool calls, extraction, vectors
#   Contents/Resources/Needle/whistle.cact    speech to text
#
# DottieNeedleEngine opens them with dlopen when first needed.
#
# The downloads are cached in ~/Library/Caches/Dottie-build, so only the
# first build after a version bump touches the network. When Hugging Face
# doesn't answer, the same files are taken out of a Dottie release that
# shipped them (pinned by its checksum). If that fails too (offline) the
# build still succeeds with a warning and the app works as before, just
# without Needle.
#
# To update: change the commits, the engine version and the checksums
# below together (the Needle lab workflow prints all of them), and empty
# BACKUP_DMG_URL until a release with the new files is out.
# =============================================================================
set -euo pipefail

NEEDLE_ENGINE_VERSION="3.3.3"
NEEDLE_REPOSITORY_COMMIT="d6c7d6a2e9655505e0f8e23339356dd1705900eb"
WHISTLE_REPOSITORY_COMMIT="741118687e1f008f06d1351a402a731274789790"

ARM64_WHEEL_SHA256="c5538e045fb26f0b6f911102516582d4434fbfa38aa28e5c2f3eb990b92aaf8d"
X86_64_WHEEL_SHA256="504b4e14dccff1d9a0591fcd78cc18063b99be396f6935a1c2b8189f0f8de89d"
NEEDLE_WEIGHTS_SHA256="c9d915eca282ed42d1a09b143b592adb4cc6744ffe2d294adf5cfc5548170c38"
WHISTLE_WEIGHTS_SHA256="b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb"

NEEDLE_BASE_URL="https://huggingface.co/Cactus-Compute/needle3/resolve/${NEEDLE_REPOSITORY_COMMIT}"
WHISTLE_BASE_URL="https://huggingface.co/Cactus-Compute/whistle/resolve/${WHISTLE_REPOSITORY_COMMIT}"

# A release of Dottie holding exactly the files pinned above.
BACKUP_DMG_URL="https://github.com/IamWasee/dottie-releases/releases/download/v1.0.97/Dottie.dmg"
BACKUP_DMG_SHA256="110fbb33b6f8b98ed8615577f3d22c4a4efd987a682e643ede3a9d5b7cfef971"

CACHE_DIR="${HOME}/Library/Caches/Dottie-build/needle/${NEEDLE_ENGINE_VERSION}-${NEEDLE_REPOSITORY_COMMIT:0:8}-${WHISTLE_REPOSITORY_COMMIT:0:8}"
CACHED_LIBRARY="${CACHE_DIR}/libneedle3.dylib"

# Xcode sets these; fall back to the build products dir for manual runs.
APP_CONTENTS="${TARGET_BUILD_DIR:?run from Xcode or set TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH:?}"
FRAMEWORKS_DIR="${APP_CONTENTS}/Frameworks"
NEEDLE_RESOURCES_DIR="${APP_CONTENTS}/Resources/Needle"

warn() {
    # Xcode shows lines starting with "warning:" in the issue navigator.
    echo "warning: Needle not bundled: $*"
    echo "warning: Dottie works as before without it (no on-Mac tool calls, meaning matches or Whistle)."
    exit 0
}

has_checksum() {
    [[ "$(shasum -a 256 "$1" | awk '{print $1}')" == "$2" ]]
}

# download_checked <url> <destination> <expected sha256>
# Fails, saying why, when the file can't be had or isn't the pinned one.
download_checked() {
    local source_url="$1" destination_path="$2" expected_sha="$3"
    # The Mac's curl can end a 504 with code 56, which plain --retry gives up
    # on, so retry any error.
    if ! curl -fsSL --retry 2 --retry-all-errors -o "$destination_path" "$source_url"; then
        echo "couldn't download ${source_url}"
        return 1
    fi
    if ! has_checksum "$destination_path" "$expected_sha"; then
        echo "$(basename "$destination_path") doesn't match its checksum (expected ${expected_sha})"
        return 1
    fi
}

# Puts libneedle3.dylib, needle3.cact and whistle.cact in the folder $1.
fetch_from_hugging_face() {
    local download_dir="$1" architecture
    local wheel_prefix="${NEEDLE_BASE_URL}/python/cactus_needle-${NEEDLE_ENGINE_VERSION}-py3-none-macosx_11_0"
    download_checked "${wheel_prefix}_arm64.whl" "${download_dir}/arm64.whl" "$ARM64_WHEEL_SHA256" || return 1
    download_checked "${wheel_prefix}_x86_64.whl" "${download_dir}/x86_64.whl" "$X86_64_WHEEL_SHA256" || return 1
    download_checked "${NEEDLE_BASE_URL}/needle3.cact" "${download_dir}/needle3.cact" "$NEEDLE_WEIGHTS_SHA256" || return 1
    download_checked "${WHISTLE_BASE_URL}/whistle.cact" "${download_dir}/whistle.cact" "$WHISTLE_WEIGHTS_SHA256" || return 1
    # The Apache-2.0 license travels with the files; it's text, so no pin.
    curl -fsSL --retry 2 -o "${download_dir}/LICENSE" "${NEEDLE_BASE_URL}/LICENSE" || rm -f "${download_dir}/LICENSE"

    # A wheel is a zip; the engine is needle/libneedle3.dylib inside it.
    for architecture in arm64 x86_64; do
        mkdir -p "${download_dir}/${architecture}"
        if ! unzip -q -o -j "${download_dir}/${architecture}.whl" "needle/libneedle3.dylib" -d "${download_dir}/${architecture}"; then
            echo "the ${architecture} wheel has no needle/libneedle3.dylib"
            return 1
        fi
    done
    lipo -create "${download_dir}/arm64/libneedle3.dylib" "${download_dir}/x86_64/libneedle3.dylib" \
        -output "${download_dir}/libneedle3.dylib" || return 1
}

# The same files out of the pinned Dottie release, also into the folder $1.
fetch_from_dottie_release() {
    local download_dir="$1" copied=0
    [[ -n "$BACKUP_DMG_URL" ]] || return 1
    local mount_point="${download_dir}/dottie-release"
    local released_contents="${mount_point}/Dottie.app/Contents"
    download_checked "$BACKUP_DMG_URL" "${download_dir}/Dottie.dmg" "$BACKUP_DMG_SHA256" || return 1
    mkdir -p "$mount_point"
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount_point" "${download_dir}/Dottie.dmg" || return 1
    cp "${released_contents}/Frameworks/libneedle3.dylib" \
        "${released_contents}/Resources/Needle/needle3.cact" \
        "${released_contents}/Resources/Needle/whistle.cact" "$download_dir/" || copied=1
    cp "${released_contents}/Resources/Needle/LICENSE" "$download_dir/" 2>/dev/null || true
    hdiutil detach -quiet "$mount_point" || hdiutil detach -quiet -force "$mount_point" || true
    [[ "$copied" == 0 ]] || return 1
    # The weights carry no signature, so they must still be the pinned ones.
    has_checksum "${download_dir}/needle3.cact" "$NEEDLE_WEIGHTS_SHA256" \
        && has_checksum "${download_dir}/whistle.cact" "$WHISTLE_WEIGHTS_SHA256"
}

download_needle() {
    local download_dir
    download_dir="$(mktemp -d)"
    trap 'rm -rf "$download_dir"' RETURN

    echo "Downloading Needle ${NEEDLE_ENGINE_VERSION} and Whistle"
    if ! fetch_from_hugging_face "$download_dir"; then
        echo "Taking Needle from a Dottie release instead"
        fetch_from_dottie_release "$download_dir" || warn "neither Hugging Face nor the Dottie release had the files"
    fi

    rm -rf "$CACHE_DIR"
    mkdir -p "$CACHE_DIR"
    mv "${download_dir}/libneedle3.dylib" "${download_dir}/needle3.cact" "${download_dir}/whistle.cact" "$CACHE_DIR/"
    [[ -f "${download_dir}/LICENSE" ]] && mv "${download_dir}/LICENSE" "$CACHE_DIR/LICENSE"
    return 0
}

if [[ ! -f "$CACHED_LIBRARY" || ! -f "${CACHE_DIR}/needle3.cact" || ! -f "${CACHE_DIR}/whistle.cact" ]]; then
    download_needle
fi

mkdir -p "$FRAMEWORKS_DIR" "$NEEDLE_RESOURCES_DIR"
ditto "$CACHED_LIBRARY" "${FRAMEWORKS_DIR}/libneedle3.dylib"
# Executable, so the release workflow's re-signing loop finds it.
chmod 755 "${FRAMEWORKS_DIR}/libneedle3.dylib"
ditto "${CACHE_DIR}/needle3.cact" "${NEEDLE_RESOURCES_DIR}/needle3.cact"
ditto "${CACHE_DIR}/whistle.cact" "${NEEDLE_RESOURCES_DIR}/whistle.cact"
if [[ -f "${CACHE_DIR}/LICENSE" ]]; then
    cp "${CACHE_DIR}/LICENSE" "${NEEDLE_RESOURCES_DIR}/LICENSE"
fi

# Nested code has to be signed before Xcode signs the app around it. Unsigned
# builds (like CI's) skip this; "-" is an ad-hoc "Sign to Run Locally" build.
if [[ "${CODE_SIGNING_ALLOWED:-NO}" == "YES" && -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
    if [[ "$EXPANDED_CODE_SIGN_IDENTITY" == "-" ]]; then
        codesign --force --sign - "${FRAMEWORKS_DIR}/libneedle3.dylib"
    else
        codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --options runtime --timestamp "${FRAMEWORKS_DIR}/libneedle3.dylib"
    fi
fi

echo "Bundled Needle ${NEEDLE_ENGINE_VERSION} at Contents/Frameworks/libneedle3.dylib with needle3.cact and whistle.cact"
