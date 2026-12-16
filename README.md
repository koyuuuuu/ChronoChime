# ChronoChime — LiveContainer対応 アナログ目覚ましアプリ

**ChronoChime** は、美しいアナログ時計をメイン画面に据え、**iOSのLiveContainer内でもロック中・消音モード（マナーモード）中に確実に鳴動する**よう設計された高機能目覚ましアプリです。

---

## 主な機能

1. **アナログ時計メイン画面（4テーマ切替）**
   - **ダークモダン（Obsidian Dark）** / **クラシック目覚まし（Classic TwinBell）** / **スイス・ミニマル（Swiss Minimal）** / **ネオン・サイバー（Midnight Neon）** の4種類の文字盤をワンタップで切替可能。
   - 滑らかな **スイープ秒針 / ステップ秒針** 切替対応。
   - 文字盤上に次のアラーム時刻を示す **アラーム針** を表示し、下部には次のアラームまでのカウントダウンと待機ステータスを表示。

2. **大量のサウンド＆ネット音源検索＆自分の音楽ライブラリ**
   - **内蔵アラーム音 42種類**: 定番ベル・電子ビープ・優しいオルゴール・マリンバ・ピアノ・自然音（小鳥・波・風鈴・梵鐘）・8bitゲーム・エレクトロ・強力サイレン等、6カテゴリ42曲をバンドル済み。
   - **ネット音源を大量検索＆オフライン保存（APIキー不要）**: アプリ内から **Internet Archive** と **Wikimedia Commons** のフリー音源（iOS再生対応の MP3/WAV/M4A/FLAC のみ自動抽出）をジャンルチップや自由キーワードで検索・試聴・端末保存できます。
   - **直接URL取り込み**: Web上の音声URL（`.mp3` / `.m4a` / `.wav` 等）を貼ってそのままローカル保存可能。
   - **ライブラリの音楽を選択**:
     - iPhoneの **「ファイル」アプリ** から MP3 / M4A / WAV / FLAC 等を取り込み（LiveContainer環境で最も安定）。
     - **Apple Music / ミュージックアプリ** からの選曲にも対応（LiveContainerのホスト `Info.plist` に権限キーが無い場合でもクラッシュしない自動ガード付き）。

3. **分単位スヌーズ＆確実に起きるオプション**
   - **スヌーズ間隔**: **1分〜60分まで1分単位**で細かく設定可能（1/3/5/7/9/10/15/20/30分のワンタッププリセット付き）。
   - **スヌーズ回数制限**: 無制限 / 1回 / 2回 / 3回 / 5回まで制限可能。
   - **解除方法の選択**: 標準タップ / **3秒長押し** / **5秒長押し** / **計算問題（1問・3問）**。
   - **音量フェードイン（10〜60秒）** ＋ **バイブレーション連動**。

4. **LiveContainer完全対応（ロック中・消音モード貫通）**
   - LiveContainerのホスト `Info.plist` に含まれるバックグラウンドオーディオ権限（`UIBackgroundModes: audio`）を活用し、アラームON時に無音キープアライブでバックグラウンド生存を維持。
   - 鳴動時は `AVAudioSession` の **`.playback`** カテゴリへ排他切替することで、**ハードウェアの消音スイッチ（マナーモード）を無視してロック中でもスピーカーから鳴動**します。
   - 電話やSiriの割り込み・イヤホン抜き差しからの自動復帰、さらに万が一OSに終了された際のバックアップローカル通知も併用。
   - 設定タブに **「5秒後ロック＆消音テスト」** を搭載しており、就寝前に自分のiPhoneで確実に鳴ることをすぐ検証できます。

---

## SideStore / LiveContainer へのインストール手順

### 方法A: SideStore ソースを追加してインストール（おすすめ・自動アップデート対応）
1. iPhoneの **SideStore** アプリを開き、**Sources（ソース）** → 右上の **「＋」** をタップします。
2. 以下のURLを追加します：
   ```
   https://github.com/koyuuuuu/ChronoChime/releases/latest/download/source.json
   ```
3. 追加された **ChronoChime** ソースからアプリをインストールします（LiveContainer内で起動したい場合は、SideStoreの「Share / Open in LiveContainer」または下記 `.ipa` 直リンクからLiveContainerへインポートしてください）。

### 方法B: `.ipa` を直接ダウンロードして LiveContainer に入れる
- 最新版 `.ipa` URL：
  ```
  https://github.com/koyuuuuu/ChronoChime/releases/latest/download/ChronoChime.ipa
  ```
- iPhoneでダウンロードし、**LiveContainer** の **「＋」** からインポートして起動してください。

### 方法C: MacのXcodeでビルドする場合
```bash
brew install xcodegen
cd ChronoChime
xcodegen generate
open ChronoChime.xcodeproj
```
Xcodeが開いたらターゲットデバイスを選んでビルド、またはProduct → Archiveで書き出せます。

---

## LiveContainerで確実に鳴らすための注意点
- **タスクキルしない**: 就寝時はアプリを終了（上にスワイプ）せず、アラームONのまま画面をロックするかホーム画面に戻してください。
- **メディア音量を0にしない**: 消音スイッチ（マナーモード）は貫通して鳴りますが、iPhone本体のメディア音量が0だと音が出ません。
- **別アプリへ切り替えない**: LiveContainerの標準モードでは同時に1アプリのみ実行されます。寝る前にChronoChimeを開いた状態（またはLiveContainerのMultitaskモードを有効）にして画面ロックしてください。
- **事前の5秒テスト**: 初回は「LiveContainer」タブの **「5秒後にテスト鳴動を開始」** を押し、すぐ画面ロック＋消音モードONにして鳴ることを確認するのがおすすめです。

---

## 内蔵サウンドの再生成（開発者向け）
```bash
node scripts/generate_sounds.mjs
node scripts/generate_icon.mjs
```
（Node.js と `ffmpeg` が必要です）
