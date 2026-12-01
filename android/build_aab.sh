#!/usr/bin/env bash
# Build the Google Play bundle (.aab) for Trust Issues.
#
#   android/build_aab.sh <tools-dir> <upload-keystore.jks> <out.aab>
#
# <tools-dir> holds Google's tools, downloaded from https://dl.google.com/dl/android/maven2/com/android/tools/build/ :
#   bundletool.jar (+ its dependencies in lib/), a2/aapt2 (unzipped from the aapt2 linux jar),
#   android-4.1.1.4.jar and dalvik-dx.jar (see build_apk.py).
# The upload keystore password is read from $UPLOAD_KEY_PASSWORD. Never commit the keystore or its password.
#
# Steps: build the APK with build_apk.py -> aapt2 converts its resources to the protobuf format bundles use
# -> repackage as the "base" module -> bundletool build-bundle -> sign with the upload key (jarsigner).
# Bump VERSION_CODE in build_apk.py before every upload: Play rejects a version code it has already seen.
set -euo pipefail
TOOLS=$1 KEYSTORE=$2 OUT=$3
: "${UPLOAD_KEY_PASSWORD:?set UPLOAD_KEY_PASSWORD}"
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
BT="java -cp $TOOLS/bundletool.jar:$TOOLS/lib/* com.android.tools.build.bundletool.BundleToolMain"

# build_apk.py signs the APK; any key works here because the bundle is re-signed with the upload key below
openssl genrsa -out "$WORK/throwaway.pem" 2048 2>/dev/null
python3 "$HERE/build_apk.py" --android-jar "$TOOLS/android-4.1.1.4.jar" --dx-jar "$TOOLS/dalvik-dx.jar" \
  --key "$WORK/throwaway.pem" --out "$WORK/app.apk"
"$TOOLS/a2/aapt2" convert --output-format proto -o "$WORK/proto.apk" "$WORK/app.apk"
mkdir -p "$WORK/x" "$WORK/base/manifest" "$WORK/base/dex"
(cd "$WORK/x" && unzip -q ../proto.apk)
cp "$WORK/x/AndroidManifest.xml" "$WORK/base/manifest/"
cp "$WORK/x/resources.pb" "$WORK/base/"
cp "$WORK/x/"classes*.dex "$WORK/base/dex/"
cp -r "$WORK/x/res" "$WORK/x/assets" "$WORK/base/"
(cd "$WORK/base" && zip -qr ../base.zip .)
$BT build-bundle --modules="$WORK/base.zip" --output="$OUT" --overwrite
jarsigner -keystore "$KEYSTORE" -storepass "$UPLOAD_KEY_PASSWORD" -sigalg SHA256withRSA -digestalg SHA-256 "$OUT" upload
$BT validate --bundle="$OUT" >/dev/null
echo "built $OUT"
