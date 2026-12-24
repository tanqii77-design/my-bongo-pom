#!/bin/bash
set -e

cd "$(dirname "$0")"

APP_NAME="MyBongoPom"
APP_BUNDLE="${APP_NAME}.app"
INSTALL_DIR="$HOME/Applications"

echo "🐶 正在构建 ${APP_BUNDLE}..."

mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cat << 'PLIST' > "${APP_BUNDLE}/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>MyBongoPom</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.mybongopom</string>
    <key>CFBundleName</key>
    <string>MyBongoPom</string>
    <key>CFBundleDisplayName</key>
    <string>MyBongoPom</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# 生成黑金博美 App 图标
cat << 'ICONSWIFT' > /tmp/make_pom_icon.swift
import Cocoa

let size: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx

let bgRect = NSRect(x: 64, y: 64, width: 896, height: 896)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 200, yRadius: 200)
let grad = NSGradient(colors: [
    NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.25, alpha: 1.0),
    NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
])!
grad.draw(in: bgPath, angle: -90)

NSColor(calibratedRed: 0.78, green: 0.85, blue: 0.94, alpha: 0.35).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

let furBlack = NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.14, alpha: 1.0)
let furCharcoal = NSColor(calibratedRed: 0.18, green: 0.18, blue: 0.22, alpha: 1.0)
let furGold = NSColor(calibratedRed: 0.87, green: 0.62, blue: 0.27, alpha: 1.0)
let furGoldLight = NSColor(calibratedRed: 0.94, green: 0.75, blue: 0.43, alpha: 1.0)

for left in [true, false] {
    let outer = NSBezierPath()
    let inner = NSBezierPath()
    if left {
        outer.move(to: NSPoint(x: 270, y: 600))
        outer.curve(to: NSPoint(x: 315, y: 830), controlPoint1: NSPoint(x: 240, y: 715), controlPoint2: NSPoint(x: 265, y: 820))
        outer.curve(to: NSPoint(x: 435, y: 675), controlPoint1: NSPoint(x: 365, y: 830), controlPoint2: NSPoint(x: 415, y: 750))
        outer.close()
        inner.move(to: NSPoint(x: 305, y: 640))
        inner.line(to: NSPoint(x: 325, y: 775))
        inner.line(to: NSPoint(x: 400, y: 675))
        inner.close()
    } else {
        outer.move(to: NSPoint(x: 754, y: 600))
        outer.curve(to: NSPoint(x: 709, y: 830), controlPoint1: NSPoint(x: 784, y: 715), controlPoint2: NSPoint(x: 759, y: 820))
        outer.curve(to: NSPoint(x: 589, y: 675), controlPoint1: NSPoint(x: 659, y: 830), controlPoint2: NSPoint(x: 609, y: 750))
        outer.close()
        inner.move(to: NSPoint(x: 719, y: 640))
        inner.line(to: NSPoint(x: 699, y: 775))
        inner.line(to: NSPoint(x: 624, y: 675))
        inner.close()
    }
    furBlack.setFill()
    outer.fill()
    furGoldLight.setFill()
    inner.fill()
}

let head = NSBezierPath(ovalIn: NSRect(x: 232, y: 225, width: 560, height: 480))
furBlack.setFill()
head.fill()

let lTuft = NSBezierPath(ovalIn: NSRect(x: 195, y: 280, width: 170, height: 185))
let rTuft = NSBezierPath(ovalIn: NSRect(x: 659, y: 280, width: 170, height: 185))
furCharcoal.setFill()
lTuft.fill()
rTuft.fill()

let lCheek = NSBezierPath(ovalIn: NSRect(x: 268, y: 285, width: 135, height: 125))
let rCheek = NSBezierPath(ovalIn: NSRect(x: 621, y: 285, width: 135, height: 125))
furGold.setFill()
lCheek.fill()
rCheek.fill()

let muzzle = NSBezierPath(ovalIn: NSRect(x: 412, y: 265, width: 200, height: 145))
furGoldLight.setFill()
muzzle.fill()

let lBrow = NSBezierPath(ovalIn: NSRect(x: 356, y: 505, width: 68, height: 42))
let rBrow = NSBezierPath(ovalIn: NSRect(x: 600, y: 505, width: 68, height: 42))
furGold.setFill()
lBrow.fill()
rBrow.fill()

for cx in [390.0, 634.0] {
    let eye = NSBezierPath(ovalIn: NSRect(x: cx - 36, y: 445 - 36, width: 72, height: 72))
    NSColor(calibratedRed: 0.03, green: 0.03, blue: 0.05, alpha: 1.0).setFill()
    eye.fill()
    let s1 = NSBezierPath(ovalIn: NSRect(x: cx - 18, y: 452, width: 25, height: 25))
    NSColor.white.setFill()
    s1.fill()
    let s2 = NSBezierPath(ovalIn: NSRect(x: cx + 8, y: 425, width: 12, height: 12))
    NSColor(calibratedWhite: 1.0, alpha: 0.85).setFill()
    s2.fill()
}

let nose = NSBezierPath(ovalIn: NSRect(x: 486, y: 350, width: 52, height: 40))
NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.07, alpha: 1.0).setFill()
nose.fill()
let nShine = NSBezierPath(ovalIn: NSRect(x: 498, y: 374, width: 16, height: 10))
NSColor(calibratedWhite: 1.0, alpha: 0.55).setFill()
nShine.fill()

let mouth = NSBezierPath()
mouth.lineWidth = 9
mouth.lineCapStyle = .round
mouth.move(to: NSPoint(x: 512, y: 350))
mouth.line(to: NSPoint(x: 512, y: 325))
mouth.move(to: NSPoint(x: 468, y: 322))
mouth.curve(to: NSPoint(x: 512, y: 325), controlPoint1: NSPoint(x: 480, y: 304), controlPoint2: NSPoint(x: 500, y: 304))
mouth.curve(to: NSPoint(x: 556, y: 322), controlPoint1: NSPoint(x: 524, y: 304), controlPoint2: NSPoint(x: 544, y: 304))
NSColor(calibratedRed: 0.14, green: 0.09, blue: 0.07, alpha: 1.0).setStroke()
mouth.stroke()

NSGraphicsContext.restoreGraphicsState()
let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: URL(fileURLWithPath: "/tmp/pom_icon_1024.png"))
ICONSWIFT

swift /tmp/make_pom_icon.swift
mkdir -p /tmp/MyBongoPom.iconset
sips -z 16 16 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_16x16.png >/dev/null
sips -z 32 32 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_32x32.png >/dev/null
sips -z 64 64 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_32x32@2x.png >/dev/null
sips -z 128 128 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_128x128.png >/dev/null
sips -z 256 256 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_256x256.png >/dev/null
sips -z 512 512 /tmp/pom_icon_1024.png --out /tmp/MyBongoPom.iconset/icon_512x512.png >/dev/null
cp /tmp/pom_icon_1024.png /tmp/MyBongoPom.iconset/icon_512x512@2x.png

python3 -c '
import struct, os
chunks = []
for ostype, fname in [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_32x32.png"),
    ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png"),
]:
    with open(os.path.join("/tmp/MyBongoPom.iconset", fname), "rb") as f:
        data = f.read()
    chunks.append(ostype.encode("ascii") + struct.pack(">I", len(data) + 8) + data)
body = b"".join(chunks)
icns = b"icns" + struct.pack(">I", len(body) + 8) + body
with open("MyBongoPom.app/Contents/Resources/AppIcon.icns", "wb") as f:
    f.write(icns)
'
rm -rf /tmp/MyBongoPom.iconset /tmp/pom_icon_1024.png /tmp/make_pom_icon.swift

swiftc -O main.swift -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" -framework Cocoa -framework ApplicationServices -framework IOKit
codesign --force --deep --sign - "${APP_BUNDLE}"

mkdir -p "${INSTALL_DIR}"
rm -rf "${INSTALL_DIR}/${APP_BUNDLE}"
cp -R "${APP_BUNDLE}" "${INSTALL_DIR}/${APP_BUNDLE}"
touch "${INSTALL_DIR}/${APP_BUNDLE}"
open "${INSTALL_DIR}/${APP_BUNDLE}"

echo "✅ 安装完成！已安装到 ${INSTALL_DIR}/${APP_BUNDLE} 并启动。"
echo "👉 如需监听全局按键，请在「系统设置 → 隐私与安全性 → 辅助功能」中开启 MyBongoPom。"
