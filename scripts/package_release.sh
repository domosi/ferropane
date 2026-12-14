#!/usr/bin/env zsh
set -euo pipefail

SKIP_NOTARIZE=0
INSTALL_LOCAL=0
REVEAL_FINDER=0

for arg in "$@"; do
  case "$arg" in
    --skip-notarize) SKIP_NOTARIZE=1 ;;
    --install) INSTALL_LOCAL=1 ;;
    --reveal|--open) REVEAL_FINDER=1 ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

RAW_VER="$(awk '/^version:/ {print $2; exit}' "$ROOT_DIR/pubspec.yaml")"
SHORT_VER="${RAW_VER%%+*}"
BUILD_NUM="${RAW_VER#*+}"
if [[ "$BUILD_NUM" == "$RAW_VER" || -z "$BUILD_NUM" ]]; then
  BUILD_NUM="1"
fi

echo "==> Building release FerroPane.app v${SHORT_VER} (${BUILD_NUM})..."
./scripts/run_macos_no_xcode.sh --ci

APP_BUNDLE="$ROOT_DIR/build/FerroPane.app"
DIST_DIR="$ROOT_DIR/build/dist"
DMG_STAGING="$ROOT_DIR/build/dmg_staging"
PKG_WORK="$ROOT_DIR/build/pkg_work"

rm -rf "$DIST_DIR" "$DMG_STAGING" "$PKG_WORK"
mkdir -p "$DIST_DIR" "$DMG_STAGING" "$PKG_WORK"

# ----------------------------------------------------------------------------
# 1. Build Drag-and-Drop Disk Image (FerroPane-macos-arm64.dmg) & Notarize
# ----------------------------------------------------------------------------
echo "==> Creating FerroPane-macos-arm64.dmg..."
ditto "$APP_BUNDLE" "$DMG_STAGING/FerroPane.app"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create \
  -volname "FerroPane ${SHORT_VER}" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DIST_DIR/FerroPane-macos-arm64.dmg"
rm -rf "$DMG_STAGING"

APP_SIGN_IDENTITY="${APPLE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | grep -o '"Developer ID Application:[^"]*"' | head -n 1 | tr -d '"' || true)}"
PKG_SIGN_IDENTITY="${APPLE_INSTALLER_IDENTITY:-$(security find-identity -v | grep -o '"Developer ID Installer:[^"]*"' | head -n 1 | tr -d '"' || true)}"

notarize_and_staple_file() {
  local target_file="$1"
  if [[ "$SKIP_NOTARIZE" -eq 1 ]]; then
    return 1
  fi
  if [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
    echo "==> Submitting $(basename "$target_file") to Apple Notary Service (env credentials)..."
    xcrun notarytool submit "$target_file" \
      --apple-id "$APPLE_ID" \
      --team-id "$APPLE_TEAM_ID" \
      --password "$APPLE_APP_SPECIFIC_PASSWORD" \
      --wait
    return 0
  elif xcrun notarytool history --keychain-profile "ferropane-notary" >/dev/null 2>&1; then
    echo "==> Submitting $(basename "$target_file") to Apple Notary Service (Keychain profile: ferropane-notary)..."
    xcrun notarytool submit "$target_file" \
      --keychain-profile "ferropane-notary" \
      --wait
    return 0
  fi
  return 1
}

if [[ -n "$APP_SIGN_IDENTITY" ]]; then
  echo "==> Signing FerroPane-macos-arm64.dmg with Developer ID: $APP_SIGN_IDENTITY..."
  codesign --force --timestamp --sign "$APP_SIGN_IDENTITY" "$DIST_DIR/FerroPane-macos-arm64.dmg"

  if notarize_and_staple_file "$DIST_DIR/FerroPane-macos-arm64.dmg"; then
    echo "==> Stapling Apple Notarization ticket to FerroPane.app and FerroPane-macos-arm64.dmg..."
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler staple "$DIST_DIR/FerroPane-macos-arm64.dmg"
    xcrun stapler validate "$APP_BUNDLE"
    xcrun stapler validate "$DIST_DIR/FerroPane-macos-arm64.dmg"
  fi
fi

# ----------------------------------------------------------------------------
# 2. Build Native macOS Guided Wizard Installer (FerroPane-macos-arm64.pkg)
#    Uses the signed (& stapled) FerroPane.app so /Applications/FerroPane.app
#    carries its full Developer ID signature and notarization ticket.
# ----------------------------------------------------------------------------
echo "==> Building native macOS PKG installer (FerroPane-macos-arm64.pkg)..."
PKG_APP_ROOT="$PKG_WORK/root_app"
PKG_CLI_ROOT="$PKG_WORK/root_cli"
PKG_SCRIPTS_APP="$PKG_WORK/scripts_app"
PKG_RESOURCES="$PKG_WORK/resources"
PKG_COMPONENTS="$PKG_WORK/components"

mkdir -p "$PKG_APP_ROOT/Applications" \
         "$PKG_CLI_ROOT/usr/local/bin" \
         "$PKG_SCRIPTS_APP" \
         "$PKG_RESOURCES" \
         "$PKG_COMPONENTS"

ditto "$APP_BUNDLE" "$PKG_APP_ROOT/Applications/FerroPane.app"

cat > "$PKG_SCRIPTS_APP/preinstall" << 'EOF'
#!/bin/sh
osascript -e 'tell application "FerroPane" to quit' >/dev/null 2>&1 || true
rm -rf "/Applications/TC-Mac.app" 2>/dev/null || true
exit 0
EOF

cat > "$PKG_SCRIPTS_APP/postinstall" << 'EOF'
#!/bin/sh
if [ -d "/Applications/FerroPane.app" ]; then
  xattr -dr com.apple.quarantine "/Applications/FerroPane.app" 2>/dev/null || true
  LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [ -x "$LSREG" ]; then
    "$LSREG" -f "/Applications/FerroPane.app" >/dev/null 2>&1 || true
  fi
fi
exit 0
EOF
chmod 755 "$PKG_SCRIPTS_APP/preinstall" "$PKG_SCRIPTS_APP/postinstall"

cat > "$PKG_CLI_ROOT/usr/local/bin/ferropane" << 'EOF'
#!/bin/sh
if [ $# -gt 0 ]; then
  exec open -a "/Applications/FerroPane.app" --args "$@"
else
  exec open -a "/Applications/FerroPane.app"
fi
EOF
chmod 755 "$PKG_CLI_ROOT/usr/local/bin/ferropane"

# Force BundleIsRelocatable=false so macOS Installer ALWAYS installs to /Applications/FerroPane.app
pkgbuild --analyze --root "$PKG_APP_ROOT" "$PKG_WORK/app_component.plist"
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$PKG_WORK/app_component.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$PKG_WORK/app_component.plist"
/usr/libexec/PlistBuddy -c "Set :0:BundleHasStrictIdentifier true" "$PKG_WORK/app_component.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :0:BundleHasStrictIdentifier bool true" "$PKG_WORK/app_component.plist"

pkgbuild \
  --root "$PKG_APP_ROOT" \
  --component-plist "$PKG_WORK/app_component.plist" \
  --scripts "$PKG_SCRIPTS_APP" \
  --identifier "com.domosi.ferropane.pkg.app" \
  --version "$SHORT_VER" \
  --install-location "/" \
  "$PKG_COMPONENTS/FerroPaneApp.pkg"

pkgbuild \
  --root "$PKG_CLI_ROOT" \
  --identifier "com.domosi.ferropane.pkg.cli" \
  --version "$SHORT_VER" \
  --install-location "/" \
  "$PKG_COMPONENTS/FerroPaneCLI.pkg"

if [[ -f "$ROOT_DIR/LICENSE" ]]; then
  cp "$ROOT_DIR/LICENSE" "$PKG_RESOURCES/LICENSE.txt"
fi

cat > "$PKG_RESOURCES/welcome.html" << EOF
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  :root { color-scheme: light dark; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
    font-size: 13px;
    line-height: 1.55;
    margin: 12px 16px;
  }
  h1 { font-size: 20px; margin-bottom: 6px; }
  .tag {
    display: inline-block;
    font-family: Menlo, monospace;
    font-size: 11px;
    padding: 2px 7px;
    border-radius: 5px;
    background: rgba(56, 189, 248, 0.18);
    margin-bottom: 12px;
  }
  ul { padding-left: 18px; margin-top: 6px; }
  li { margin-bottom: 5px; }
  code { font-family: Menlo, monospace; font-size: 12px; }
</style>
</head>
<body>
  <h1>FerroPane ${SHORT_VER}</h1>
  <div class="tag">Apple Silicon (arm64) • macOS 14.0+ • Rust Core + 120Hz Dual UI</div>
  <p>This installer places <strong>FerroPane.app</strong> into <code>/Applications</code> and optionally installs the <code>ferropane</code> command-line launcher into <code>/usr/local/bin</code>.</p>
  <ul>
    <li><strong>Dual-Pane File Operations:</strong> APFS Copy-on-Write (<code>F5</code>), Move (<code>F6</code>), Background Queue (<code>F2</code>), Archive VFS &amp; Packing (<code>Alt+F5</code> / <code>Alt+F9</code>).</li>
    <li><strong>Remote VFS &amp; Keychain Security:</strong> SFTP, FTP/FTPS, SMB, S3 Cloud, and WebDAV (<code>⌘K</code> / <code>Ctrl+F</code>) with <code>F4</code> remote auto-upload and macOS Keychain storage.</li>
    <li><strong>Inspection &amp; Comparison:</strong> Memory-mapped <code>F3</code> Lister, <code>Ctrl+Q</code> Quick View, Folder Synchronize (<code>⌘D</code>), Content Diff (<code>⇧⌘D</code>), and Checksums (<code>⇧⌘K</code>).</li>
  </ul>
</body>
</html>
EOF

cat > "$PKG_RESOURCES/conclusion.html" << EOF
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  :root { color-scheme: light dark; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
    font-size: 13px;
    line-height: 1.55;
    margin: 12px 16px;
  }
  h1 { font-size: 19px; margin-bottom: 8px; }
  code {
    font-family: Menlo, monospace;
    font-size: 12px;
    padding: 2px 5px;
    border-radius: 4px;
    background: rgba(128, 128, 128, 0.16);
  }
</style>
</head>
<body>
  <h1>FerroPane ${SHORT_VER} Installed</h1>
  <p>You can now launch <strong>FerroPane</strong> from <strong>Applications</strong>, Spotlight, or Terminal:</p>
  <p><code>ferropane</code> &nbsp;or&nbsp; <code>open -a FerroPane</code></p>
  <p>Useful shortcuts: <code>⌘B</code> / <code>Ctrl+D</code> (Directory Hotlist &amp; Workspace Pairs), <code>⌘K</code> / <code>Ctrl+F</code> (Remote VFS Connections), <code>⌘U</code> (Switch macOS / Material 3 UI).</p>
</body>
</html>
EOF

LICENSE_LINE=""
if [[ -f "$PKG_RESOURCES/LICENSE.txt" ]]; then
  LICENSE_LINE='  <license file="LICENSE.txt" mime-type="text/plain"/>'
fi

cat > "$PKG_WORK/Distribution.xml" << EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>FerroPane ${SHORT_VER}</title>
  <organization>com.domosi</organization>
  <options customize="allow" require-scripts="false" rootVolumeOnly="true" hostArchitectures="arm64"/>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <volume-check>
    <allowed-os-versions>
      <os-version min="14.0"/>
    </allowed-os-versions>
  </volume-check>
  <welcome file="welcome.html" mime-type="text/html"/>
${LICENSE_LINE}
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <choices-outline>
    <line choice="choice_app"/>
    <line choice="choice_cli"/>
  </choices-outline>
  <choice id="choice_app"
          visible="true"
          enabled="false"
          selected="true"
          title="FerroPane Application"
          description="Installs FerroPane.app into /Applications.">
    <pkg-ref id="com.domosi.ferropane.pkg.app"/>
  </choice>
  <choice id="choice_cli"
          visible="true"
          enabled="true"
          selected="true"
          title="Terminal CLI Launcher (ferropane)"
          description="Installs /usr/local/bin/ferropane to open FerroPane from Terminal.">
    <pkg-ref id="com.domosi.ferropane.pkg.cli"/>
  </choice>
  <pkg-ref id="com.domosi.ferropane.pkg.app" version="${SHORT_VER}" onConclusion="none">FerroPaneApp.pkg</pkg-ref>
  <pkg-ref id="com.domosi.ferropane.pkg.cli" version="${SHORT_VER}" onConclusion="none">FerroPaneCLI.pkg</pkg-ref>
</installer-gui-script>
EOF

UNSIGNED_PKG="$PKG_WORK/FerroPane-unsigned.pkg"
FINAL_PKG="$DIST_DIR/FerroPane-macos-arm64.pkg"

productbuild \
  --distribution "$PKG_WORK/Distribution.xml" \
  --resources "$PKG_RESOURCES" \
  --package-path "$PKG_COMPONENTS" \
  "$UNSIGNED_PKG"

if [[ -n "$PKG_SIGN_IDENTITY" ]]; then
  echo "==> Signing FerroPane-macos-arm64.pkg with Developer ID Installer: $PKG_SIGN_IDENTITY..."
  productsign --timestamp --sign "$PKG_SIGN_IDENTITY" "$UNSIGNED_PKG" "$FINAL_PKG"
  if notarize_and_staple_file "$FINAL_PKG"; then
    xcrun stapler staple "$FINAL_PKG"
    xcrun stapler validate "$FINAL_PKG"
  fi
else
  mv "$UNSIGNED_PKG" "$FINAL_PKG"
fi

rm -rf "$PKG_WORK"

# ----------------------------------------------------------------------------
# 3. Build Portable ZIP Archive (FerroPane-macos-arm64.zip) & Checksums
# ----------------------------------------------------------------------------
echo "==> Creating FerroPane-macos-arm64.zip..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$DIST_DIR/FerroPane-macos-arm64.zip"

echo "==> Generating SHA256SUMS.txt..."
(
  cd "$DIST_DIR" && \
  shasum -a 256 \
    FerroPane-macos-arm64.pkg \
    FerroPane-macos-arm64.dmg \
    FerroPane-macos-arm64.zip > SHA256SUMS.txt
)

if [[ "$INSTALL_LOCAL" -eq 1 ]]; then
  echo "==> Installing FerroPane.app to /Applications/FerroPane.app..."
  rm -rf "/Applications/TC-Mac.app" "/Applications/FerroPane.app"
  ditto "$APP_BUNDLE" "/Applications/FerroPane.app"
fi

echo "==> Release installer artifacts ready in $DIST_DIR:"
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"

if [[ "$REVEAL_FINDER" -eq 1 ]]; then
  open -R "$DIST_DIR/FerroPane-macos-arm64.pkg"
fi
