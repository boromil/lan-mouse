#!/usr/bin/env bash
# build-macos-app.sh
#
# Assembles a self-contained "Lan Mouse.app" bundle for macOS by:
#   1. Building the Rust daemon (no GTK dependency)
#   2. Building the Swift frontend with SPM
#   3. Wiring them together into a .app bundle
#   4. Ad-hoc code-signing the result
#
# Usage:
#   scripts/build-macos-app.sh [--release]          # default: debug
#   scripts/build-macos-app.sh --release             # optimised build
#
# The output is placed at:  target/macos-app/Lan Mouse.app
#
# Requirements: rsvg-convert (brew install librsvg), iconutil, codesign

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SWIFT_PKG="${REPO_ROOT}/lan-mouse-swift"
SVG_ICON="${REPO_ROOT}/lan-mouse-gtk/resources/de.feschber.LanMouse.svg"

RELEASE=0
for arg in "$@"; do
    case "$arg" in
        --release) RELEASE=1 ;;
    esac
done

if [[ "$RELEASE" -eq 1 ]]; then
    CARGO_FLAGS="--release"
    SWIFT_FLAGS="-c release"
    RUST_TARGET_DIR="${REPO_ROOT}/target/release"
    SWIFT_TARGET_DIR="${SWIFT_PKG}/.build/release"
else
    CARGO_FLAGS=""
    SWIFT_FLAGS="-c debug"
    RUST_TARGET_DIR="${REPO_ROOT}/target/debug"
    SWIFT_TARGET_DIR="${SWIFT_PKG}/.build/debug"
fi

APP_DIR="${REPO_ROOT}/target/macos-app/Lan Mouse.app"
CONTENTS="${APP_DIR}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

# ---------------------------------------------------------------------------
# generate_icns <svg> <out.icns>
#
# Renders the SVG at 1024×1024 with ~9% padding (82% fill) via rsvg-convert
# + a small Swift helper, then downscales to all required sizes with sips.
# Requires: rsvg-convert (brew install librsvg)
# ---------------------------------------------------------------------------
generate_icns() {
    local src_svg="$1"
    local out_icns="$2"

    if ! command -v rsvg-convert &>/dev/null; then
        echo "WARNING: rsvg-convert not found — run: brew install librsvg" >&2
        return
    fi

    # 1. Render SVG at 82% of 1024 = 840 px
    local TMP_INNER
    TMP_INNER="$(mktemp /tmp/lanmouse_inner_XXXXXX)"
    rsvg-convert -w 840 -h 840 --keep-aspect-ratio "${src_svg}" -o "${TMP_INNER}.png"

    # 2. Composite onto a 1024×1024 transparent canvas (92px padding each side)
    local TMP_1024
    TMP_1024="$(mktemp /tmp/lanmouse_1024_XXXXXX)"
    swift - "${TMP_INNER}.png" "${TMP_1024}.png" << 'SWIFTEOF'
import AppKit
import Foundation
let args = CommandLine.arguments
let src = args[1], dst = args[2]
let canvas = 1024, inner = 840, offset = (canvas - inner) / 2
let img = NSImage(contentsOfFile: src)!
let bmp = NSBitmapImageRep(bitmapDataPlanes: nil,
    pixelsWide: canvas, pixelsHigh: canvas,
    bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false,
    colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
NSColor.clear.set()
NSRect(x: 0, y: 0, width: CGFloat(canvas), height: CGFloat(canvas)).fill()
img.draw(in: NSRect(x: CGFloat(offset), y: CGFloat(offset),
                    width: CGFloat(inner), height: CGFloat(inner)),
         from: .zero, operation: .sourceOver, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()
try! bmp.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: dst))
SWIFTEOF
    rm -f "${TMP_INNER}" "${TMP_INNER}.png"

    # 3. Downscale to all required iconset sizes using sips
    local ICONSET
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "${ICONSET}"

    for SIZE in 16 32 128 256 512; do
        sips -z ${SIZE} ${SIZE}                 "${TMP_1024}.png" --out "${ICONSET}/icon_${SIZE}x${SIZE}.png"     > /dev/null
        local DOUBLE=$(( SIZE * 2 ))
        sips -z ${DOUBLE} ${DOUBLE}             "${TMP_1024}.png" --out "${ICONSET}/icon_${SIZE}x${SIZE}@2x.png"  > /dev/null
    done
    rm -f "${TMP_1024}" "${TMP_1024}.png"

    iconutil --convert icns --output "${out_icns}" "${ICONSET}"
    rm -rf "$(dirname "${ICONSET}")"
}

echo "==> Building Rust daemon (no GTK)…"
(cd "${REPO_ROOT}" && cargo build ${CARGO_FLAGS} --no-default-features)

echo "==> Building Swift frontend…"
(cd "${SWIFT_PKG}" && swift build ${SWIFT_FLAGS})

echo "==> Assembling .app bundle…"
rm -rf "${APP_DIR}"
mkdir -p "${MACOS}" "${RESOURCES}"

# Swift binary → bundle executable
cp "${SWIFT_TARGET_DIR}/LanMouseApp" "${MACOS}/LanMouseApp"

# Rust daemon → sits next to the Swift binary so AppDelegate can find it
cp "${RUST_TARGET_DIR}/lan-mouse" "${MACOS}/lan-mouse"

# Info.plist
cp "${SWIFT_PKG}/Info.plist" "${CONTENTS}/Info.plist"

# SPM asset bundle → copy raw bundle (SPM debug mode copies .xcassets as raw
# files rather than compiling them to a .car; the Swift app handles this with
# a direct PNG path fallback in StatusBarController.menuBarImage()).
ASSET_BUNDLE="${SWIFT_TARGET_DIR}/LanMouse_LanMouseApp.bundle"
DEST_BUNDLE="${RESOURCES}/LanMouse_LanMouseApp.bundle"
if [[ -d "${ASSET_BUNDLE}" ]]; then
    cp -R "${ASSET_BUNDLE}" "${DEST_BUNDLE}"
fi

# Build AppIcon.icns from the official SVG
echo "==> Building AppIcon.icns from SVG…"
generate_icns "${SVG_ICON}" "${RESOURCES}/AppIcon.icns"

echo "==> Code-signing…"
# Prefer the persistent local identity so TCC remembers the Accessibility grant
# across rebuilds. Fall back to ad-hoc (-) if it's not available (e.g. CI).
if security find-identity -v -p codesigning 2>/dev/null | grep -q "Lan Mouse Dev"; then
    SIGN_ID="Lan Mouse Dev"
else
    SIGN_ID="-"
fi
echo "    identity: ${SIGN_ID}"

# Deep-sign the whole bundle first.
codesign --force --deep --sign "${SIGN_ID}" "${APP_DIR}"

# Re-sign the daemon with the same bundle identifier as the UI app so that macOS
# TCC ties both binaries to de.feschber.LanMouse. Without this, --deep signs it
# as a plain binary (identifier "lan-mouse") and the daemon never receives the
# Accessibility grant — causing CGEventTap creation to fail silently.
codesign --force --sign "${SIGN_ID}" \
    --identifier "de.feschber.LanMouse" \
    "${MACOS}/lan-mouse"

echo ""
echo "Done: ${APP_DIR}"
