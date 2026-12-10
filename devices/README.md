# andon-devices

andon のセッションの状態を、机の上の小さな端末に出すためのもの。PC 側のブリッジと、端末ごとのプログラムを置く。

いまの端末は M5Stack CoreS3 だけで、MicroPython（M5Stack の UIFlow2）で書いている。

## 構成

```
bridge/serial/       USB シリアルのブリッジ（PowerShell）。state.json を読んで端末へ送る。どの端末でも同じ
protocol.md          ブリッジから端末への送り方
python/              Python の端末で共通の判定（andon_model.py）。PC の Python でもテストする
devices/cores3/      CoreS3 のプログラム（main.py、画面、設定、フォント）
tools/               フォントを作る道具、画面のプレビュー、CoreS3 へ写す道具
tests/               PC で動かすテスト（Python と、ブリッジの PowerShell）
```

- **共通にするもの:** andon からのデータ、ブリッジ、送り方、Python の端末の判定（音を鳴らすか、経過の書き方、切り詰め）。
- **端末ごとに決めるもの:** 画面の大きさ、行の数、向き、フォント、明るさ。端末のディレクトリに置く。
- **Release のタグ:** 端末名を頭に付ける（例: `cores3-v0.1.0`）。

## CoreS3

### 要るもの

- M5Stack CoreS3 と、データ通信のできる USB-C のケーブル
- PC: Python と `pip install mpremote`（PATH に入らないことがあるので、`python -m mpremote` で呼ぶ）。andon は「デバイスに書き出す」をオンにしておく。

### 1. UIFlow2 を書き込む

書き込むと、それまでのファームウェア（C++ 版など）は消える。2026-12-10 に、UIFlow2 2.5.5 で動くことを確かめた。

**esptool で書く（確かめた方法）:**

1. GitHub の m5stack/uiflow-micropython の Release から、`uiflow-…-esp32s3-spiram-16mb-cores3-v<バージョン>-<日付>.bin` を取ってくる。Release に出ている SHA-256 と同じかを確かめる。
2. ブートローダーを含むまるごとのイメージなので、0x0 に書く。

   ```powershell
   python -m esptool --chip esp32s3 --port COM5 --baud 1500000 write-flash 0x0 <取ってきた .bin>
   ```

3. UIFlow2 は USB の作りが違うので、**COM の番号が変わる**（例: COM5 → COM6。USB の ID は VID 303A、PID 811A）。ブリッジは VID 303A を探すので、指定は要らない。
4. 起動の設定を「main.py を直接動かす」にする。UIFlow2 は、この設定を NVS の `uiflow` の `boot_option` に持つ（0 = main.py を直接動かす、1 = 起動のメニューとネットワークの設定、2 = ネットワークの設定だけ）。最初の起動では Wi-Fi の準備が動いていて、ふつうの繋ぎ方では入れないので、`resume` を付ける。

   ```powershell
   python -m mpremote connect COM6 resume exec "import esp32; n = esp32.NVS('uiflow'); n.set_u8('boot_option', 0); n.commit()"
   ```

**M5Burner の Web 版で書く:** CoreS3 → UIFlow2.0 CoreS3 を選び、起動の設定を「Run main.py directly」にする。Wi-Fi の設定は要らない（このプログラムは Wi-Fi を使わない）。

### 2. 繋がるかと、使う機能があるかを確かめる

```powershell
python -m mpremote connect COM6 exec "import sys; print(sys.implementation)"
python -m mpremote connect COM6 exec "import M5; M5.begin(); L = M5.Lcd; print(L.width(), L.height(), [n for n in ('newCanvas', 'fillRect', 'fillScreen', 'setRotation', 'setBrightness') if hasattr(L, n)])"
```

### 3. プログラムを写す

ブリッジを止めてから、このリポジトリの根で実行する。

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\deploy-cores3.ps1 -Port COM6 -Demo
```

`-Demo` を付けると、作り物の行が出る（日本語、色、切り詰めの確かめ用）。付けずに写し直すと、デモは消える。2 回目からは `-SkipFonts` で、フォントを写さずに済む。ただし、フォントの形が変わったとき（JAF1 から JAF2 など。`ja_font.py` は古い形を読まない）は、フォントも写す。

字が横倒しや上下逆なら、`devices/cores3/config.py` の `ROTATION` を 0〜3 で試す。

### 4. ブリッジと繋ぐ

```powershell
powershell -ExecutionPolicy Bypass -File .\bridge\serial\andon-bridge.ps1
```

ブリッジは、Espressif の USB（VID 303A）の COM ポートを探し、`{"t":"who"}` で名乗りを求める。`{"t":"hello",...}` と答えた端末にだけ状態を送る（`protocol.md`）。ほかの ESP32 のボードが挿さっていても、そちらには送らない。ポートを決めたいときは `-Port COM6` のように指定する（指定しても、名乗らない機器には送らない）。ログは `%LOCALAPPDATA%\andon\device\bridge.log`（`接続: COM6（cores3）` のように、名乗った名前も出る）。

### 確かめること

2026-12-10 に、UIFlow2 2.5.5 で全部を確かめた（接続待ちの画面で `draw 164ms`、`cv 1`）。

- [ ] 一覧が出て、andon と同じ並びになる
- [ ] 許可待ちで赤く点滅し、音が 2 回鳴る。完了で 1 回鳴る
- [ ] 長押しで消音（帯に「消音」）
- [ ] 入りきらないとき、帯の右に「ほか N 件」（狭いときは「+N」）
- [ ] 長い名前は右端で「…」、長いフォルダは最後のフォルダ名だけになる
- [ ] USB を抜くと約 6 秒で「接続待ち」になり、挿し直すと戻る
- [ ] 接続待ちの画面の下の数字: `up`（動いている秒）、`rx`（受け取ったバイト）、`draw`（1 回描くのにかかった時間）、`cv`（裏の画面を使えたか）、画面の大きさ

### うまくいかないとき

- **画面が真っ暗、または何も変わらない:** 「main.py を直接動かす」では、エラーが画面に出ない。PC で次を実行すると、エラーの文が PC に出る（ブリッジは止めておく）。

  ```powershell
  python -m mpremote connect COM6 exec "import main"
  ```

- **C++ 版に戻す:** UIFlow2 はブートローダーとパーティションも書き換えるので、アプリだけでなく全部を書き直す。C++ 版のリポジトリの `firmware` で `python -m platformio run -e landscape -t upload --upload-port COM5`。C++ 版は名乗らないので、このリポジトリのブリッジは送らない。C++ 版には、C++ 版のリポジトリのブリッジを使う。

## PC での確かめ

```powershell
python tests\test_model.py          # 判定、フォント、画面の組み立て（Pillow があれば）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Bridge.ps1   # ブリッジの名乗りの扱い（pwsh でも動かす）
python tools\preview.py             # out\ に画面の PNG を描く（実機と同じ screen.py とフォントを使う）
```

## フォント

`devices/cores3/fonts/ja16.bin`（16px、10839 字）と `ja24.bin`（24px、帯と接続待ちの画面に使う字だけ）は、M5GFX に入っている efont（`lgfx_efont_ja.c`）から `tools/efont_to_jaf.py` で作った。C++ 版と同じ字の形と送り幅（→ “” é なども半角）になる。形は JAF2（`devices/cores3/ja_font.py` の先頭に書いた）。efont のライセンスは `devices/cores3/fonts/COPYRIGHT-efont.txt`。
