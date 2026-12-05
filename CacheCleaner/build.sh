#!/bin/zsh
# Builds "Cache Cleaner.app" and installs it into ~/Applications.
set -e
cd "${0:A:h}"
APP="build/Cache Cleaner.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset

# Universal binary: Apple silicon + Intel.
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos14 -parse-as-library \
    CacheCleaner.swift -o build/CacheCleaner-$arch
done
lipo -create build/CacheCleaner-arm64 build/CacheCleaner-x86_64 -output "$APP/Contents/MacOS/CacheCleaner"

# Pass --no-install to only build (used for releases).
[[ "$1" == "--no-install" ]] && NO_INSTALL=1

swift make-icon.swift build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Cache Cleaner</string>
  <key>CFBundleDisplayName</key><string>Cache Cleaner</string>
  <key>CFBundleIdentifier</key><string>local.cachecleaner</string>
  <key>CFBundleExecutable</key><string>CacheCleaner</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

codesign --force --sign - "$APP"
if [[ -n $NO_INSTALL ]]; then
  ditto -c -k --keepParent "$APP" "build/Cache-Cleaner.zip"
  echo "Built: build/Cache-Cleaner.zip"
  exit 0
fi
mkdir -p ~/Applications
rm -rf ~/Applications/"Cache Cleaner.app"
cp -R "$APP" ~/Applications/
echo "Installed: ~/Applications/Cache Cleaner.app"
