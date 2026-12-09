#!/usr/bin/env bash
# OmniFont Hook 构建（LSPosed 模块 APK）
set -euo pipefail
cd "$(dirname "$0")"

ANDROID_JAR=${ANDROID_JAR:-tools/android.jar}
XPOSED_JAR=${XPOSED_JAR:-tools/xposed-api.jar}
R8_JAR=${R8_JAR:-tools/r8.jar}
KEYSTORE=${KEYSTORE:-keystore/release.jks}
KS_PASS=${KS_PASS:-omnifont123}
KEY_ALIAS=${KEY_ALIAS:-omnifont}
OUT=dist/OmniFont-Hook.apk

[ -f "$ANDROID_JAR" ] || { echo "缺少 $ANDROID_JAR"; exit 1; }
[ -f "$XPOSED_JAR" ] || { echo "缺少 $XPOSED_JAR"; exit 1; }

rm -rf build-hook && mkdir -p build-hook/classes build-hook/dex dist

echo "[1/5] 图标"
if [ -d app/res/mipmap-xxxhdpi ]; then
    cp -r app/res/mipmap-* app-hook/res/ 2>/dev/null || true
else
    python3 tools/gen_icon.py
    cp -r app/res/mipmap-* app-hook/res/ 2>/dev/null || true
fi

echo "[2/5] javac"
find app-hook/src -name '*.java' > build-hook/sources.txt
javac -source 8 -target 8 -nowarn -encoding UTF-8 \
    -classpath "$ANDROID_JAR:$XPOSED_JAR" -d build-hook/classes @build-hook/sources.txt

echo "[3/5] d8"
if [ -f "$R8_JAR" ]; then
    java -cp "$R8_JAR" com.android.tools.r8.D8 --min-api 26 --no-desugaring --release \
        --output build-hook/dex $(find build-hook/classes -name '*.class')
else
    d8 --min-api 26 --no-desugaring --release --output build-hook/dex $(find build-hook/classes -name '*.class')
fi

echo "[4/5] 打包 + 元数据"
aapt package -f -M app-hook/AndroidManifest.xml -S app-hook/res -A app-hook/assets \
    -I "$ANDROID_JAR" -F build-hook/unsigned.apk
(cd build-hook/dex && aapt add ../unsigned.apk classes.dex >/dev/null)

# LSPosed 新格式元数据（必须在 APK 根的 META-INF/xposed/）
(cd app-hook && zip -q -r ../build-hook/unsigned.apk META-INF/xposed)

zipalign -f -p 4 build-hook/unsigned.apk build-hook/aligned.apk

echo "[5/5] 签名"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -keystore "$KEYSTORE" -alias "$KEY_ALIAS" \
        -storepass "$KS_PASS" -keypass "$KS_PASS" -keyalg RSA -keysize 2048 \
        -validity 10000 -dname "CN=OmniFont, OU=Dev, O=yunyu614, C=CN" >/dev/null 2>&1
fi
apksigner sign --ks "$KEYSTORE" --ks-pass "pass:$KS_PASS" --key-pass "pass:$KS_PASS" \
    --out "$OUT" build-hook/aligned.apk

ls -lh "$OUT"
echo "构建完成：$OUT"
