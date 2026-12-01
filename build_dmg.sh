#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="Antigrav"
VERSION="${VERSION:-0.1.0}"
STAGE_DIR="$(mktemp -d /tmp/antigrav-pkg.XXXXXX)"
trap 'rm -rf "$STAGE_DIR"' EXIT
APP_BUNDLE="$STAGE_DIR/${APP_NAME}.app"
DMG_PATH="$DIST_DIR/${APP_NAME}.dmg"
DMG_STAGING="$STAGE_DIR/dmg_staging"
mkdir -p "$DIST_DIR"

echo "🔨 Building ${APP_NAME} v${VERSION} (release)..."
swift build --package-path "$ROOT_DIR" -c release

BIN_DIR="$(swift build --package-path "$ROOT_DIR" -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
RES_BUNDLE="$BIN_DIR/${APP_NAME}_${APP_NAME}.bundle"

echo "📦 Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE" "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp "$ROOT_DIR/Sources/Antigrav/Resources/chat.html" "$APP_BUNDLE/Contents/Resources/chat.html"
if [ -d "$RES_BUNDLE" ]; then
  cp -R "$RES_BUNDLE" "$APP_BUNDLE/Contents/Resources/"
fi

# Generate native macOS squircle app icon (.icns)
ICONSET_DIR="$STAGE_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

func renderIcon(px: Int) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.08
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let grad = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.22, blue: 0.48, alpha: 1.0),
        NSColor(calibratedRed: 0.10, green: 0.52, blue: 0.92, alpha: 1.0),
        NSColor(calibratedRed: 0.35, green: 0.78, blue: 0.98, alpha: 1.0),
    ])!
    grad.draw(in: path, angle: -45)

    let highlight = NSBezierPath(
        roundedRect: NSRect(x: inset + s * 0.03, y: s * 0.52, width: rect.width - s * 0.06, height: rect.height * 0.42),
        xRadius: radius * 0.85,
        yRadius: radius * 0.85
    )
    NSColor.white.withAlphaComponent(0.16).setFill()
    highlight.fill()

    NSColor.white.withAlphaComponent(0.28).setStroke()
    path.lineWidth = max(1.0, s * 0.015)
    path.stroke()

    if let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .medium)
        if let styled = sym.withSymbolConfiguration(cfg) {
            let tinted = NSImage(size: styled.size, flipped: false) { r in
                styled.draw(in: r)
                NSColor.white.set()
                r.fill(using: .sourceAtop)
                return true
            }
            let drawRect = NSRect(
                x: (s - styled.size.width) / 2,
                y: (s - styled.size.height) / 2,
                width: styled.size.width,
                height: styled.size.height
            )
            tinted.draw(in: drawRect)
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, name) in sizes {
    if let data = renderIcon(px: px) {
        try data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>Antigrav</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.callum.antigrav</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Antigrav</string>
    <key>CFBundleDisplayName</key>
    <string>Antigrav</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

SIGN_IDENTITY="${CODESIGN_IDENTITY:-Antigrav Local Dev}"
xattr -cr "$APP_BUNDLE"
if security find-identity -v -p codesigning | grep -q "\"${SIGN_IDENTITY}\""; then
  echo "✍️ Signing ${APP_BUNDLE} with certificate \"${SIGN_IDENTITY}\"..."
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
  echo "✍️ Certificate \"${SIGN_IDENTITY}\" not found, falling back to ad-hoc signing..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "💿 Creating ${DMG_PATH}..."
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH"
rm -rf "$DMG_STAGING" "$APP_BUNDLE"

ls -lh "$DMG_PATH"
echo "✅ Done! DMG ready at: $DMG_PATH"
