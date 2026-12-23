#!/bin/sh
# Builds Chum.app. `sh bundle.sh /Applications` installs it there; with no folder, it stays here.
set -eu
dest=$(cd "${1:-$(dirname "$0")}" && pwd)
cd "$(dirname "$0")"
app=.blood/Chum.app
blood build chum.main -o .blood/chum-app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .blood/chum-app "$app/Contents/MacOS/Chum"
cp -R assets/fonts "$app/Contents/Resources/fonts"
cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>Chum</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>local.chum</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Chum</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.6.3</string>
  <key>CFBundleVersion</key><string>11</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
# Swap the finished app in whole, so a failed build never leaves a broken one behind.
rm -rf "$dest/Chum.app"
mv "$app" "$dest/Chum.app"
echo "built $dest/Chum.app"
