#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:-1.1}"
NAME="ChuckieEgg-v${VERSION}-macOS-arm64"
BUILD_DIR="${CHUCKIE_BUILD_DIR:-$HOME/Developer/Builds/ChuckieEgg}"
DIST="$BUILD_DIR/dist"
APP="$BUILD_DIR/Chuckie Egg.app"

./bundle_app.sh
python3 docs/guide/build_guide.py
GUIDE="ChuckieEgg_UserGuide.pdf"

mkdir -p "$DIST"
rm -f "$DIST/${NAME}.zip" "$DIST/${NAME}.dmg" "$DIST/SHA256SUMS-v${VERSION}.txt"

STAGE="$(mktemp -d)"
mkdir -p "$STAGE/$NAME"
ditto --norsrc --noextattr "$APP" "$STAGE/$NAME/Chuckie Egg.app"
cp "$GUIDE" "$STAGE/$NAME/"
(cd "$STAGE" && ditto -c -k --norsrc --noextattr --keepParent "$NAME" "$DIST/${NAME}.zip")
ln -s /Applications "$STAGE/$NAME/Applications"
hdiutil create -volname "Chuckie Egg ${VERSION}" -srcfolder "$STAGE/$NAME" -ov -format UDZO -fs HFS+ "$DIST/${NAME}.dmg" >/dev/null
rm -rf "$STAGE"

(cd "$DIST" && shasum -a 256 "${NAME}.dmg" "${NAME}.zip" > "SHA256SUMS-v${VERSION}.txt")
ls -l "$DIST"
cat "$DIST/SHA256SUMS-v${VERSION}.txt"
