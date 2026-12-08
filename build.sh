#!/usr/bin/env bash
# OmniFont 构建脚本
# 依赖：JDK（javac/keytool）、Android build-tools（aapt/zipalign/apksigner）、R8
set -euo pipefail
cd "$(dirname "$0")"

ANDROID_JAR=${ANDROID_JAR:-tools/android.jar}
R8_JAR=${R8_JAR:-tools/r8.jar}
KEYSTORE=${KEYSTORE:-keystore/release.jks}
KS_PASS=${KS_PASS:-omnifont123}
KEY_ALIAS=${KEY_ALIAS:-omnifont}
OUT=dist/OmniFont.apk

[ -f "$ANDROID_JAR" ] || { echo "缺少 $ANDROID_JAR"; exit 1; }

rm -rf build && mkdir -p build/classes build/dex dist keystore

echo "[1/5] 生成图标"
python3 tools/gen_icon.py

echo "[2/5] javac"
find app/src -name '*.java' > build/sources.txt
javac -source 8 -target 8 -nowarn -encoding UTF-8 \
    -classpath "$ANDROID_JAR" -d build/classes @build/sources.txt

echo "[3/5] d8"
if [ -f "$R8_JAR" ]; then
    java -cp "$R8_JAR" com.android.tools.r8.D8 --min-api 26 --no-desugaring --release \
        --output build/dex $(find build/classes -name '*.class')
else
    d8 --min-api 26 --no-desugaring --release --output build/dex $(find build/classes -name '*.class')
fi

echo "[4/5] 打包 + 对齐"
aapt package -f -M app/AndroidManifest.xml -S app/res -I "$ANDROID_JAR" -F build/unsigned.apk
(cd build/dex && aapt add ../unsigned.apk classes.dex >/dev/null)
zipalign -f -p 4 build/unsigned.apk build/aligned.apk

echo "[5/5] 签名"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -keystore "$KEYSTORE" -alias "$KEY_ALIAS" \
        -storepass "$KS_PASS" -keypass "$KS_PASS" -keyalg RSA -keysize 2048 \
        -validity 10000 -dname "CN=OmniFont, OU=Dev, O=yunyu614, C=CN" >/dev/null 2>&1
fi
apksigner sign --ks "$KEYSTORE" --ks-pass "pass:$KS_PASS" --key-pass "pass:$KS_PASS" \
    --out "$OUT" build/aligned.apk

ls -lh "$OUT"
echo "构建完成：$OUT"
