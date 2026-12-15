#!/bin/bash
# tako:run: ./app/build.sh
# clip2pdf.app をビルドする。出力は app/build/clip2pdf.app。
#
# 環境変数 CODESIGN_IDENTITY に Developer ID を入れると、その証明書で
# 署名する（Hardened Runtime ＋ entitlements 付き。公証に出せる形）。
# 省略した場合はアドホック署名。配布まで行うなら app/sign.sh を使う。
set -eu
cd "$(dirname "$0")"
OUT=build
APP="$OUT/clip2pdf.app"
IDENTITY="${CODESIGN_IDENTITY:-}"
# 配備ターゲット。-target を省くと swiftc はビルドした Mac の OS を配備ターゲットに
# するので、その機械でしか起動しないアプリになる（Info.plist の
# LSMinimumSystemVersion は Launch Services 向けの申告で、dyld は見ない）。
# ここを変えたら Info.plist の LSMinimumSystemVersion も合わせること。
DEPLOY=13.0

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# Intel と Apple Silicon の両方で動くようユニバーサルにする
swiftc -O -target "arm64-apple-macos$DEPLOY"  -o "$OUT/clip2pdf-arm64"  main.swift
swiftc -O -target "x86_64-apple-macos$DEPLOY" -o "$OUT/clip2pdf-x86_64" main.swift
lipo -create "$OUT/clip2pdf-arm64" "$OUT/clip2pdf-x86_64" \
  -o "$APP/Contents/MacOS/clip2pdf"
rm -f "$OUT/clip2pdf-arm64" "$OUT/clip2pdf-x86_64"
cp Info.plist "$APP/Contents/Info.plist"

if [ -n "$IDENTITY" ]; then
  # AppleEvent を送るので entitlements が要る。付け忘れると署名は通るのに
  # Keynote を操作できないアプリになる
  codesign --force --timestamp --options runtime \
    --entitlements clip2pdf.entitlements \
    --sign "$IDENTITY" "$APP"
  echo "署名: $IDENTITY" >&2
else
  # 署名しないと起動時に弾かれることがあるのでアドホック署名する
  codesign --force --sign - "$APP" >/dev/null 2>&1 \
    || echo "警告: 署名に失敗しました（起動はできます）" >&2
fi

echo "$PWD/$APP"
echo "起動: open $APP"
