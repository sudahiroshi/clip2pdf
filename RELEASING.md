# 配布の手順

clip2pdf の配り方は 3 通りあります。下に行くほど受け取る人が楽になり、
用意する側の手間（と費用）が増えます。

| 方法 | 受け取る人の手間 | 用意する側 |
| --- | --- | --- |
| ソースからビルドしてもらう | `git clone` して `./app/build.sh` | 何も要らない |
| Releases にビルド済み `.app` を置く | ダウンロード＋**警告を手動で解除** | タグを push するだけ |
| Developer ID で署名・公証して置く | ダウンロードして開くだけ | Apple Developer Program（年 $99） |

## 1. ソース配布

README の手順そのままです。**自分でビルドした `.app` には quarantine 属性が付かない**ので、
Gatekeeper に止められません。未署名のまま配るなら一番トラブルが少ない方法です。

## 2. Releases にビルド済みアプリを置く

**手元で署名・公証した zip を添付します。** GitHub のランナーには証明書が無く、
そこでビルドすると未署名になってしまうためです（`.github/workflows/build.yml` は
ビルドが通るかを確かめるだけで、Releases には何も載せません）。

```sh
./app/sign.sh                       # 署名 → 公証 → staple → app/build/clip2pdf.app.zip
V=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" app/Info.plist)
gh release create "v$V" app/build/clip2pdf.app.zip --title "clip2pdf v$V" --notes "..."
```

タグは `app/Info.plist` の `CFBundleShortVersionString` に合わせます
（先に上げ忘れると、配布物と名乗るバージョンが食い違います）。

公証まで通っていれば、**受け取った人はダウンロードして開くだけ**です。警告も
`xattr` での解除も要りません。確かめるには、ダウンロードと同じ印を付けて判定させます。

```sh
ditto -x -k app/build/clip2pdf.app.zip /tmp/qtest/
xattr -w com.apple.quarantine "0083;00000000;Safari;00000000-0000-0000-0000-000000000000" /tmp/qtest/clip2pdf.app
spctl --assess --type execute -vvv /tmp/qtest/clip2pdf.app   # → accepted
```

署名せずに配る場合（`./app/build.sh` のアドホック署名のまま）は、受け取った人に
次のどちらかをしてもらう必要があります。macOS 15 以降は「右クリック → 開く」では
回避できません。

- 一度開こうとしてから、システム設定 > プライバシーとセキュリティ > 「このまま開く」
- または `xattr -dr com.apple.quarantine /Applications/clip2pdf.app`

また、**アドホック署名はビルドのたびに変わる**ため、アプリを更新すると
オートメーション／アクセシビリティの許可を取り直すことになります。

## 3. Developer ID で署名して公証する

Apple Developer Program に加入し、「Developer ID Application」証明書を
キーチェーンに入れてから行います。公証まで通せば、受け取った人はダウンロードして
そのまま開けます。**署名が安定するので、アプリを更新しても許可が維持されます。**

### スクリプトで行う

```sh
# 初回だけ: 公証の認証情報を保存する（App 用パスワードは appleid.apple.com で発行）
xcrun notarytool store-credentials clip2pdf \
  --apple-id "<Apple ID>" --team-id "<チームID>" --password "<App 用パスワード>"

./app/sign.sh                  # ビルド → 署名 → 公証 → staple → 配布用 zip
SKIP_NOTARIZE=1 ./app/sign.sh  # 署名だけ（手元で使う分にはこれで十分）
```

証明書はキーチェーンから自動で探します（`CODESIGN_IDENTITY` で明示も可）。
公証のプロファイル名は既定で `clip2pdf`、`NOTARY_PROFILE` で変えられます。
`app/build.sh` も `CODESIGN_IDENTITY` を渡せば Developer ID で署名します。

### 中で何をしているか

```sh
# 1. ビルド
./app/build.sh

# 2. 署名（Hardened Runtime ＋ entitlements）
#    AppleEvent を送るアプリなので com.apple.security.automation.apple-events が要る
codesign --force --timestamp --options runtime \
  --entitlements app/clip2pdf.entitlements \
  --sign "Developer ID Application: YOUR NAME (TEAMID)" \
  app/build/clip2pdf.app

# 3. 固めて公証に出す
ditto -c -k --keepParent app/build/clip2pdf.app clip2pdf.app.zip
xcrun notarytool submit clip2pdf.app.zip \
  --apple-id "you@example.com" --team-id "TEAMID" \
  --password "アプリ用パスワード" --wait

# 4. 結果をアプリに貼り付けて、固め直す
xcrun stapler staple app/build/clip2pdf.app
rm clip2pdf.app.zip
ditto -c -k --keepParent app/build/clip2pdf.app clip2pdf.app.zip

# 5. 確認（accepted / Notarized Developer ID と出れば成功）
spctl -a -vvv -t install app/build/clip2pdf.app
```

`--password` には Apple ID のパスワードではなく
[アプリ用パスワード](https://support.apple.com/ja-jp/102654)を使います。
`xcrun notarytool store-credentials` で一度保存しておくと、以後は
`--keychain-profile <名前>` で済みます。

### GitHub Actions で署名・公証まで行う場合

リポジトリの Secrets に次を入れ、`release.yml` のビルド後に署名の手順を足します。

| Secret | 中身 |
| --- | --- |
| `CERT_P12_BASE64` | 書き出した証明書（.p12）を `base64` にしたもの |
| `CERT_PASSWORD` | .p12 のパスワード |
| `NOTARY_APPLE_ID` / `NOTARY_TEAM_ID` / `NOTARY_PASSWORD` | 公証用 |

ランナー上では一時キーチェーンを作って証明書を取り込みます。

```sh
security create-keychain -p "$RANDOM_PW" build.keychain
security default-keychain -s build.keychain
security unlock-keychain -p "$RANDOM_PW" build.keychain
echo "$CERT_P12_BASE64" | base64 -d > cert.p12
security import cert.p12 -k build.keychain -P "$CERT_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$RANDOM_PW" build.keychain
```

**証明書と鍵はリポジトリに置かないでください。** 必ず Secrets 経由で渡します。

### 署名したか確かめる

```sh
codesign --verify --strict --verbose=2 app/build/clip2pdf.app
codesign -d --entitlements - --xml app/build/clip2pdf.app | grep apple-events
spctl --assess --type execute -vvv app/build/clip2pdf.app
```

`spctl` の結果は、公証前なら `rejected / source=Unnotarized Developer ID`、
公証して staple した後なら `accepted / source=Notarized Developer ID` になります。

**entitlements の確認は省かないでください。** Hardened Runtime を有効にすると
AppleEvent の送信が既定で塞がれるため、`com.apple.security.automation.apple-events`
が入っていないと、署名も公証も通るのに Keynote を操作できないアプリになります。

## 公開前の確認

- `LICENSE` があるか（MIT）
- README の導入手順が clone からになっているか
- `git status` が綺麗か（`app/build/` と `node_modules/` は `.gitignore` 済み）
- 個人のパスや秘密が混ざっていないか：`git grep -n "/Users/"`
- `app/Info.plist` の `CFBundleShortVersionString` を上げたか（タグと揃える）
- `./tests/run_tests.sh` が通るか
- **配布するバイナリの対応機種が落ちていないか**（下記）

### 対応機種を確かめる

```sh
BIN=app/build/clip2pdf.app/Contents/MacOS/clip2pdf
lipo -archs "$BIN"                      # → x86_64 arm64
vtool -show-build "$BIN" | grep minos   # → 両スライスとも minos 13.0
```

**ここは必ず見てください。** `swiftc` は `-target` が無いとビルドした Mac の OS を
配備ターゲットにするため、**ビルドした機械でしか起動しないアプリ**が出来上がります。
`Info.plist` の `LSMinimumSystemVersion` は Launch Services 向けの申告で dyld は見ないので、
そちらが 13.0 でも当てになりません。v1.1 は実際にこれで、arm64 専用・`minos 27.0` の
バイナリを配ってしまいました（v1.1.1 で修正）。

配備ターゲットは `app/build.sh` の `DEPLOY` です。変えたら `Info.plist` の
`LSMinimumSystemVersion` と README の動作環境も合わせてください。
