#!/bin/bash
set -e

echo "==> Building Kakia DB.app for release..."
./bundle.sh

APP_NAME="Kakia DB"
# Override with VERSION=1.2.3 ./create_dmg.sh
VERSION="${VERSION:-1.1.0}"
DMG_NAME="KakiaDB-${VERSION}.dmg"
STAGING_DIR=".dmg_staging"

echo "==> Preparing DMG staging environment..."
rm -rf "$STAGING_DIR" "$DMG_NAME"
mkdir -p "$STAGING_DIR"

cp -R "$APP_NAME.app" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

# Include README in DMG
cat << EOF > "$STAGING_DIR/README.txt"
$APP_NAME — A native macOS database client
==========================================

To install:
Drag $APP_NAME.app into the Applications folder.

Engines:
  PostgreSQL · MySQL · SQLite · MongoDB · Redis
  ClickHouse · LibSQL / Turso · Cloudflare D1

What it does:
  - Multi-tab query workspace with SQL highlighting
  - Virtualized results grid, full-value row inspector
  - Clickable foreign keys that open the related row
  - ER diagrams with PK/FK edges and auto-layout
  - Command palette, query history, CSV/JSON export
  - Passwords stored in the macOS Keychain
  - Cloudflare D1 picks up your local Wrangler login

Requires macOS 13 or later.
EOF

echo "==> Creating compressed disk image ($DMG_NAME)..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_NAME"

rm -rf "$STAGING_DIR"

echo "✓ Successfully created $DMG_NAME"
ls -lh "$DMG_NAME"
