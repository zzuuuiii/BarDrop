#!/bin/bash
# Baut BarDrop.app (Universal: Apple Silicon + Intel) und BarDrop.dmg.
# Läuft auf macOS mit Xcode bzw. den Command Line Tools.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="BarDrop"
VERSION="$(cat Resources/VERSION | tr -d '[:space:]')"
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}"
# Commit, aus dem die App gebaut ist (in den Einstellungen bei Beta-Versionen zu sehen)
COMMIT="$(git rev-parse --short=7 HEAD 2>/dev/null || echo unbekannt)"
OUT="build"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> Kompiliere $APP $VERSION ($BUILD_NUMBER)"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> Erzeuge App-Bundle"
APP_DIR="$OUT/$APP.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/$APP" "$APP_DIR/Contents/MacOS/$APP"
# macOS erwartet nur Zahlen (1.29.0); die volle Version mit „-beta.N“ steht in BarDropVersion
SHORT="${VERSION%%-*}"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__SHORT__/$SHORT/g" -e "s/__BUILD__/$BUILD_NUMBER/g" \
    -e "s/__COMMIT__/$COMMIT/g" Resources/Info.plist > "$APP_DIR/Contents/Info.plist"
printf "APPL????" > "$APP_DIR/Contents/PkgInfo"
# Google-Client-Secret nur beim Bauen eintragen (GitHub-Secret BARDROP_GOOGLE_CLIENT_SECRET),
# nie im Repo. Ohne die Variable bleibt der Wert aus Resources/Info.plist
if [ -n "${BARDROP_GOOGLE_CLIENT_SECRET:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :BarDropCloudGoogleClientSecret $BARDROP_GOOGLE_CLIENT_SECRET" "$APP_DIR/Contents/Info.plist"
  echo "==> Google-Client-Secret eingetragen"
fi

echo "==> Erzeuge App-Icon"
bash scripts/compile_app_icon.sh "$APP_DIR" "$OUT"

# Symbole der .bdrop-Dateien (festes Symbol und Quick-Look-Erweiterung je Plugin)
scripts/build_plugin_icons.sh "$APP_DIR" arm64 x86_64

# Feste Signatur, wenn das Zertifikat da ist (Geheimnisse in GitHub), sonst ad hoc
scripts/sign_app.sh "$APP_DIR"

echo "==> Erzeuge DMG"
# Installationsfenster mit Pfeil und Hinweis zum ersten Start (Gestaltung in dmg/, gleich für alle Apps).
# dmgbuild schreibt die Anordnung direkt, ohne den Finder fernzusteuern. Fällt das aus, gibt es die schlichte Variante.
DMGBUILD=$(command -v dmgbuild || true)
if [ -z "$DMGBUILD" ] && python3 -m venv "$OUT/venv" && "$OUT/venv/bin/pip" install --quiet dmgbuild; then
  DMGBUILD="$OUT/venv/bin/dmgbuild"
fi
if [ -n "$DMGBUILD" ]; then
  "$DMGBUILD" -s dmg/settings.py -D app="$APP_DIR" -D filesystem=HFS+ -D format=UDZO \
    "$APP" "$OUT/$APP.dmg"
else
  echo "::warning::dmgbuild nicht verfügbar, schlichtes DMG"
  STAGE="$OUT/dmg"
  mkdir -p "$STAGE"
  cp -R "$APP_DIR" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "$APP" -srcfolder "$STAGE" -ov -format UDZO "$OUT/$APP.dmg"
fi

lipo -info "$APP_DIR/Contents/MacOS/$APP"
echo "==> Fertig: $OUT/$APP.dmg"
