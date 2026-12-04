#!/bin/bash
set -e

swift build -c release

APP_DIR="Kakia DB.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
rm -rf "DBExplorer.app"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

cp ".build/release/DBExplorer" "$MACOS_DIR/KakiaDB"
chmod +x "$MACOS_DIR/KakiaDB"

if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat << 'EOF' > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>KakiaDB</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>dev.kakia.db</string>
    <key>CFBundleName</key>
    <string>Kakia DB</string>
    <key>CFBundleDisplayName</key>
    <string>Kakia DB</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Ad-hoc sign the whole bundle with a stable identity. The linker only signs the
# bare binary (Identifier=DBExplorer), which leaves the bundle unsigned and makes
# macOS treat every launch as a different app for Keychain ACLs.
codesign --force --sign - --timestamp=none "$APP_DIR" 2>/dev/null || {
  echo "warning: ad-hoc codesign failed" >&2
}

echo "✓ Successfully built Kakia DB.app"
