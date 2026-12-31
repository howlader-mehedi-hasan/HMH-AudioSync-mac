#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
tools="$sdk/build-tools/${BUILD_TOOLS:-36.0.0}"
jar="$sdk/platforms/${ANDROID_PLATFORM:-android-37.0}/android.jar"
version=$(sed -n 's/.*android:versionName="\([^"]*\)".*/\1/p' AndroidManifest.xml)
mkdir -p build "releases/v$version"
work=$(mktemp -d "$PWD/build/compile.XXXXXX")
mkdir -p "$work"/{classes,gen,dex}
"$tools/aapt2" compile --dir res -o "$work/res.zip"
"$tools/aapt2" link -I "$jar" -o "$work/base.apk" --manifest AndroidManifest.xml --java "$work/gen" "$work/res.zip"
javac --release 11 -encoding UTF-8 -cp "$jar" -d "$work/classes" $(find src -name '*.java') "$work/gen/site/howlader/receive/R.java"
jar cf "$work/app.jar" -C "$work/classes" .
"$tools/d8" --release --min-api 26 --lib "$jar" --output "$work/dex" "$work/app.jar"
(cd "$work/dex" && zip -q -X "$work/base.apk" classes.dex)
"$tools/zipalign" -f 4 "$work/base.apk" "$work/aligned.apk"
umask 077
mkdir -p .signing
key=.signing/HMH-Receive.p12
if [[ ! -e "$key" && ! -e .signing/pass ]]; then
    openssl rand -hex 32 > .signing/pass
    keytool -genkeypair -storetype PKCS12 -keystore "$key" -storepass:file .signing/pass -alias receive -keyalg RSA -keysize 3072 -validity 11000 -dname "CN=HMH Audio Receive Local"
fi
"$tools/apksigner" sign --ks "$key" --ks-pass file:.signing/pass --v4-signing-enabled false --out "$work/signed.apk" "$work/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs "$work/signed.apk"
"$tools/zipalign" -c 4 "$work/signed.apk"
target="releases/v$version/HMH-Audio-Receive-$version.apk"
cp "$work/signed.apk" "$target"
chmod 644 "$target"
(cd "releases/v$version" && shasum -a 256 *.apk > SHA256SUMS)
echo "$target"
