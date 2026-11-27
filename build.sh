#!/bin/zsh
# Baut SSD-Monitor.app nach ~/Applications (nur dein Benutzer, keine Systemänderung)
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/SSD-Monitor.app"
echo "Baue $APP ..."
pkill -x SSD-Monitor 2>/dev/null || true
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/SSD-Monitor"
cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>de.dirk.ssd-monitor-app</string>
  <key>CFBundleName</key><string>SSD-Monitor</string>
  <key>CFBundleExecutable</key><string>SSD-Monitor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Fertig. Starte App ..."
open "$APP"
