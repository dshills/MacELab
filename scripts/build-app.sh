#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ELAB_DIR="${ELAB_DIR:-$(cd "$ROOT_DIR/../ELab" && pwd)}"
CONFIG="release"
INSTALL_APP=0

for arg in "$@"; do
  case "$arg" in
    debug|release)
      CONFIG="$arg"
      ;;
    --install)
      INSTALL_APP=1
      ;;
    -h|--help)
      echo "Usage: $0 [release|debug] [--install]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [release|debug] [--install]" >&2
      exit 1
      ;;
  esac
done

BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/MacELab.app"

echo "==> Building ELab Go simulation engine from $ELAB_DIR"
mkdir -p "$BUILD_DIR"
(cd "$ELAB_DIR" && go build -o "$BUILD_DIR/elab-engine" .)

echo "==> Generating Retina vector thumbnails for ELab examples"
mkdir -p "$ROOT_DIR/Sources/MacELab/Resources"
(cd "$ELAB_DIR" && go run "$ROOT_DIR/scripts/gen_thumbs.go" "$ROOT_DIR/Sources/MacELab/Resources/example-thumbnails.json")

echo "==> Building MacELab Swift executable ($CONFIG)"
cd "$ROOT_DIR"
EXTRA_SWIFT_FLAGS="${SWIFT_BUILD_FLAGS:-}"
if [ "$CONFIG" = "debug" ]; then
  # shellcheck disable=SC2086
  swift build -c debug $EXTRA_SWIFT_FLAGS
  SWIFT_BIN="$ROOT_DIR/.build/debug/MacELab"
else
  # shellcheck disable=SC2086
  swift build -c release $EXTRA_SWIFT_FLAGS
  SWIFT_BIN="$ROOT_DIR/.build/release/MacELab"
fi

echo "==> Generating MacELab app icon"
swift - "$BUILD_DIR/AppIcon.icns" <<'SWIFT'
import AppKit
import CoreGraphics

let outPath = CommandLine.arguments[1]
// Standard Apple ICNS PNG chunk types (16px to 1024px)
let entries: [(type: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

func renderIcon(px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 0.04, green: 0.14, blue: 0.18, alpha: 1),
        CGColor(red: 0.07, green: 0.25, blue: 0.30, alpha: 1),
        CGColor(red: 0.03, green: 0.09, blue: 0.12, alpha: 1)
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    ctx.setStrokeColor(CGColor(red: 0.55, green: 0.90, blue: 0.96, alpha: 0.09))
    ctx.setLineWidth(max(1, s * 0.008))
    let step = s / 8
    for i in 1..<8 {
        let p = CGFloat(i) * step
        ctx.move(to: CGPoint(x: p, y: 0)); ctx.addLine(to: CGPoint(x: p, y: s))
        ctx.move(to: CGPoint(x: 0, y: p)); ctx.addLine(to: CGPoint(x: s, y: p))
    }
    ctx.strokePath()

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let wave = CGMutablePath()
    let leftX = s * 0.18
    let rightX = s * 0.82
    let midY = s * 0.50
    let amp = s * 0.20
    for i in 0...60 {
        let t = CGFloat(i) / 60.0
        let x = leftX + (rightX - leftX) * t
        let y = midY + sin(t * .pi * 2.0) * amp * (0.35 + 0.65 * sin(t * .pi))
        if i == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
    }
    ctx.addPath(wave)
    ctx.setStrokeColor(CGColor(red: 0.36, green: 0.88, blue: 0.94, alpha: 0.32))
    ctx.setLineWidth(max(2, s * 0.10))
    ctx.strokePath()

    ctx.addPath(wave)
    ctx.setStrokeColor(CGColor(red: 0.48, green: 0.93, blue: 0.96, alpha: 1.0))
    ctx.setLineWidth(max(1.5, s * 0.042))
    ctx.strokePath()

    for pt in [CGPoint(x: leftX, y: midY), CGPoint(x: rightX, y: midY)] {
        let r = s * 0.05
        ctx.setFillColor(CGColor(red: 0.96, green: 0.78, blue: 0.42, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
    }

    ctx.restoreGState()

    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 0.55, green: 0.92, blue: 0.96, alpha: 0.35))
    ctx.setLineWidth(max(1, s * 0.014))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var cache: [Int: Data] = [:]
var body = Data()
for entry in entries {
    let png = cache[entry.px] ?? {
        let d = renderIcon(px: entry.px)
        cache[entry.px] = d
        return d
    }()
    body.append(contentsOf: entry.type.utf8)
    var chunkLen = UInt32(8 + png.count).bigEndian
    body.append(Data(bytes: &chunkLen, count: 4))
    body.append(png)
}

var icns = Data("icns".utf8)
var totalLen = UInt32(8 + body.count).bigEndian
icns.append(Data(bytes: &totalLen, count: 4))
icns.append(body)
try! icns.write(to: URL(fileURLWithPath: outPath))
SWIFT
rm -rf "$BUILD_DIR/AppIcon.iconset"

echo "==> Assembling $APP_DIR"
# Preserve the .app directory inode in place so macOS Dock bookmarks stay valid across rebuilds,
# while unlinking executable binaries first so Apple Silicon AMFI never hits a stale vnode code-signature cache.
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
rm -rf "$APP_DIR/Contents/_CodeSignature"
rm -f "$APP_DIR/Contents/MacOS/MacELab" "$APP_DIR/Contents/Resources/elab-engine"

cp "$SWIFT_BIN" "$APP_DIR/Contents/MacOS/MacELab"
cp "$BUILD_DIR/elab-engine" "$APP_DIR/Contents/Resources/elab-engine"
cp "$BUILD_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Sources/MacELab/Resources/example-thumbnails.json" "$APP_DIR/Contents/Resources/example-thumbnails.json"
chmod +x "$APP_DIR/Contents/MacOS/MacELab" "$APP_DIR/Contents/Resources/elab-engine"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>MacELab</string>
    <key>CFBundleExecutable</key>
    <string>MacELab</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.dshills.macelab</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacELab</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>elab</string>
            </array>
            <key>CFBundleTypeName</key>
            <string>ELab Circuit Project</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Sign nested helper binary explicitly first (codesign --deep skips Contents/Resources executables)
codesign --force --sign - "$APP_DIR/Contents/Resources/elab-engine"
codesign --force --deep --sign - "$APP_DIR"
touch "$APP_DIR"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR" >/dev/null 2>&1 || true

echo "==> Built $APP_DIR successfully!"

if [ "$INSTALL_APP" -eq 1 ]; then
  DEST_APP="/Applications/MacELab.app"
  echo "==> Installing to $DEST_APP"
  mkdir -p "$DEST_APP"
  rsync -a --delete "$APP_DIR/" "$DEST_APP/"
  codesign --force --sign - "$DEST_APP/Contents/Resources/elab-engine"
  codesign --force --deep --sign - "$DEST_APP"
  touch "$DEST_APP"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST_APP" >/dev/null 2>&1 || true
  echo "==> Installed $DEST_APP successfully!"
fi
