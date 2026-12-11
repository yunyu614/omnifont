#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo 'Usage: build.sh SDK_TOOLS_DIRECTORY NEW_OUTPUT_DIRECTORY' >&2
    exit 2
fi
sdk_dir=$(realpath "$1")
probe_dir=$(cd -- "$(dirname -- "$0")" && pwd)
mkdir -- "$2"
out_dir=$(realpath "$2")
mkdir "$out_dir/classes" "$out_dir/dex"

javac --release 8 -cp "$sdk_dir/android.jar" -d "$out_dir/classes" \
    "$probe_dir/../XiaomiFontProbe.java" "$probe_dir/FontInstrumentation.java" "$probe_dir/FontActivity.java"
java -cp "$sdk_dir/r8.jar" com.android.tools.r8.D8 --min-api 31 \
    --output "$out_dir/dex" "$out_dir"/classes/org/omnifont/diagnostics/*.class
aapt package -M "$probe_dir/AndroidManifest.xml" -I "$sdk_dir/android.jar" \
    -F "$out_dir/probe-unsigned.apk"
(cd "$out_dir/dex" && aapt add "$out_dir/probe-unsigned.apk" classes.dex)

# Disposable signing key for this diagnostic APK only.
keytool -genkeypair -keystore "$out_dir/probe.keystore" -storepass font-probe-test \
    -keypass font-probe-test -alias fontprobe -keyalg RSA -keysize 2048 -validity 30 \
    -dname 'CN=OmniFont Diagnostic Test'
apk="$out_dir/OmniFont-Glyph-Diagnostics.apk"
apksigner sign --ks "$out_dir/probe.keystore" --ks-pass pass:font-probe-test \
    --out "$apk" "$out_dir/probe-unsigned.apk"
apksigner verify "$apk"
printf '%s\n' "$apk"
