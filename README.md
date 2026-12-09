# CarTV

車内でスマホの画面ミラーリング、M3U IPTV・動画の視聴、ブラウザを使うためのアプリです。

- **iOS アプリ** (`ios/`, SwiftUI): IPTV / 動画プレイヤー、ブラウザ、ReplayKit による画面ミラーリング
- **車載ディスプレイ用 Web アプリ** (`web/`): 車のブラウザ(カーナビ、Android ボックス、テスラなど)で動く UI。iPhone アプリから配信するほか、単体でホスティングもできます

> ⚠️ 運転中に映像を見たり操作したりしないでください。停車中にご利用ください。
> CarTV はプレイヤーでありコンテンツは含みません。視聴権のあるストリームのみ再生してください。

## 機能

| 機能 | iOS アプリ | 車載 Web アプリ |
| --- | --- | --- |
| M3U / M3U8 プレイリスト(URL・ファイル・貼り付け) | ✅ | ✅ |
| `tvg-logo` / `group-title` / `#EXTGRP` / `#EXTVLCOPT` (User-Agent, Referer) | ✅ | ✅(ヘッダー指定はブラウザの制約で不可) |
| グループ分け・検索・お気に入り・最近見たチャンネル | ✅ | ✅ |
| HLS (m3u8) / MP4 再生、前後チャンネル切替 | ✅ AVPlayer | ✅ hls.js / ネイティブ HLS |
| AirPlay・ピクチャ・イン・ピクチャ | ✅ | – |
| 動画 URL / 端末内ファイル再生、再生履歴 | ✅ | ✅ |
| ブラウザ(ブックマーク、戻る/進む、動画インライン再生) | ✅ WKWebView | ✅ iframe(埋め込み禁止サイトは別タブ) |
| 画面ミラーリング(スマホ → 車載ブラウザ) | ✅ 送信 | ✅ 受信 |
| スマホのプレイリストを車側へ同期 | ✅ 送信 | ✅ 受信 |
| 安全運転の注意表示 | ✅ | ✅ |

## 仕組み

```
 iPhone (CarTV)                                   車載ディスプレイのブラウザ
 ┌───────────────────────────────┐   Wi-Fi /      ┌──────────────────────────┐
 │ アプリ本体                     │   インターネット共有 │ http://172.20.10.1:8080   │
 │  └ LocalWebServer :8080 ──────┼───────────────▶│  web アプリ (テレビ/動画/  │
 │     web/ と /api/playlists    │                │  ブラウザ/ミラー/設定)      │
 │ ブロードキャスト拡張           │                │                          │
 │  └ MJPEGServer :8081 ─────────┼───────────────▶│  <img src=":8081/stream.mjpg">│
 │     ReplayKit で画面キャプチャ │                └──────────────────────────┘
 └───────────────────────────────┘
```

1. iPhone の「インターネット共有」をオンにして車載ディスプレイを接続(または同じ Wi‑Fi に接続)。
2. CarTV アプリの「ミラー」タブに表示されるアドレス(例 `http://172.20.10.1:8080`)を車のブラウザで開く。
3. 画面ミラーリングは「ミラー」タブのボタン → 「ブロードキャストを開始」。車側の「ミラー」タブで「接続」。

ミラー映像は MJPEG(最大 1280px・約 20fps)で、拡張機能のメモリ上限(約 50MB)に収まるようにフレームを間引いています。

## iOS アプリのビルド

必要: macOS, Xcode 15 以降, [XcodeGen](https://github.com/yonaskolb/XcodeGen)

```sh
brew install xcodegen
cd ios
xcodegen            # CarTV.xcodeproj を生成
open CarTV.xcodeproj
```

- Bundle ID と Team は `ios/Signing.local.xcconfig`(Git 管理外)に書きます。Xcode の画面で一度設定済みなら `sh tools/save-signing.sh` で書き出せます。拡張機能の ID は自動で `<アプリのID>.Broadcast` になります。
- ブロードキャスト拡張は実機でのみ動作します(シミュレータ不可)。
- 初回起動時に「ローカルネットワーク」へのアクセス許可が求められます。
- 車載用 Web サーバー(:8080)はアプリがフォアグラウンドの間のみ動作します。ミラーリング(:8081)はブロードキャスト中ずっと動作します。

## CarPlay(オーディオ)

CarPlay では動画を表示できないため、CarTV は **オーディオアプリ** として動作します。CarPlay の画面に「お気に入り」「最近」「チャンネル」(プレイリスト・グループ別)が表示され、選んだチャンネルの音声を再生します。再生・一時停止・前後のチャンネル切替はハンドルのボタンや Now Playing 画面から操作できます。

- 実機の CarPlay で動かすには、Apple に CarPlay オーディオの使用権限(entitlement)を申請し、承認が必要です: https://developer.apple.com/contact/carplay/
- 承認前でも、Xcode の Simulator(I/O › External Displays › CarPlay)で動作を確認できます(シミュレータでは entitlement が常に有効)。
- 承認後は開発者サイトでプロビジョニングプロファイルを作り(App の分は Additional Entitlements で CarPlay Audio を選択)、`ios/Signing.local.xcconfig` に `ios/Signing.xcconfig` のコメントにある設定を追加して `xcodegen` を実行します。

## 広告と CarTV Pro

- 無料版では、使用時間 10 分(`AdManager.intervalMinutes`)ごとに全画面広告(AdMob インタースティシャル)を表示します。AdMob のポリシーに合わせ、視聴・操作中には割り込まず、時間が来たあとの「タブ切替」か「プレイヤーを閉じたとき」に表示します。
- **CarTV Pro**(自動更新サブスクリプション `cartv.pro.monthly` / `cartv.pro.yearly`)で広告が非表示になり、ブラウザの広告ブロック(設定でオン/オフ)が使えます。
- 開発中は `ios/CarTV.storekit` のテスト用ストアで購入を試せます(実際の課金は発生しません)。
- 公開前に必要なこと: `project.yml` の `GADApplicationIdentifier` と `AdManager.interstitialUnitID` を自分の AdMob の ID に変更する(現在は Google のテスト ID)、App Store Connect に同じ製品 ID のサブスクリプションを登録する、利用規約・プライバシーポリシーを用意する。

## 車載 Web アプリ単体で使う

```sh
npm run serve        # http://localhost:8000/
npm test             # M3U パーサーのテスト
```

`web/` は静的ファイルのみなので、そのまま任意の HTTPS ホスティングに置けます(PWA としてホーム画面に追加可)。
ただし HTTPS で配信したページからは `http://` のミラー映像を表示できない(混在コンテンツ)ため、ミラーリングは iPhone から配信されたページ(`http://<iPhone IP>:8080`)で使ってください。
URL からのプレイリスト読み込みは配信元の CORS 設定に依存します。読めない場合はファイルかテキスト貼り付けで追加してください。

## 構成

```
web/                 車載ディスプレイ用 Web アプリ (iOS アプリにも同梱)
  js/m3u.js          M3U パーサー
  js/app.js          UI / プレイヤー / ブラウザ / ミラー受信
  vendor/hls.min.js  hls.js 1.5.17 (Apache-2.0)
ios/
  project.yml        XcodeGen 定義
  CarTV/             SwiftUI アプリ
  BroadcastExtension/ ReplayKit 拡張 (MJPEG 配信)
tests/               パーサーのテスト
tools/serve.js       開発用サーバー
```
