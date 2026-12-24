# 開発ガイド

## 前提条件

文書検査にはGitとRubyを使います。Mac版のビルドにはmacOS 15以降とSwift 6.3以降、`swift-format` を含むCommand Line ToolsまたはXcodeが必要です。
Mac版は [Swift Build](https://docs.swift.org/main/documentation/packagemanagerdocs/swiftbuildpreview/) で構築し、写真や翻訳をアプリ内のリソースから読み込みます。古いファイルが混ざらないように毎回新しいアプリを組み立て、検査と署名に成功してから前のアプリを置き換えます。Release版では開発環境のパスが実行ファイルに残っていないことも検査します。
iPhone版にはXcodeとiOS 18以降のSDK、UIテストにはiPhoneシミュレータを用意してください。

## 操作手順

開発を許可された環境で、プロジェクトを配置するディレクトリに移動してから実行してください。
すでに取得済みの場合は、リポジトリのルートから検査を始めてください。

```sh
git clone https://github.com/satter0827/tiny-hikers.git
cd tiny-hikers
```

次のコマンドで作業中のファイルを確認し、文書と設定を検査します。

```sh
git status --short
make docs
```

検査にはGitの管理対象と、無視されていない新規ファイルを含めます。
写真などのローカル検証素材はGitが無視する `fixtures-private/` に置き、公開用の変更から外してください。

### 作業を始める

既定のブランチは `develop` です。進行中のPRと `git worktree list` を確認し、同じ処理を変更する場合は、先に取り込む変更を決めます。
作業中のファイルを保ち、独立した作業には別のworktreeを使います。新しい作業を始める例を示します。

```sh
git fetch origin
git switch --no-track -c feature/photo-navigation origin/develop
```

ブランチ名は機能変更に `feature/`、不具合修正に `fix/`、内部整理に `refactor/`、文書に `docs/`、設定や依存関係に `chore/` を使い、目的を英小文字とハイフンで続けます。

### 表示する言葉を変える

画面とVoiceOverの文章は `Sources/HikersUI/Resources`、表示名と写真の閲覧と追加の目的文は `App` の各言語の `.lproj` にあります。意味が同じ箇所は同じキーを使い、引数を含む文は語順ごと訳します。数によって形が変わる語は `Localizable.stringsdict` に定義します。[4言語の遊び方](README.md)も同時に更新します。

### 動作を確認する

1. Macで `make doctor` を実行してツールを確認します。`make format` でSwiftの書式を整え、`make check` で文書、lint、型検査を含むビルド、開発版と配布版の単体テスト、カバレッジ、MacのReleaseビルドを実行します。`make run` でアプリを起動します。
2. Xcodeの設定でiOSのシミュレータを導入します。`make simulator` で初回の白い枠、おためしからの復帰、再起動とリセット、こびとと遊び道具の追加、リプレイ、共有の取消、道の編集を検査します。4言語の写真選択、見本、リプレイの表示、英語の大きな文字、日本語の人数と個数、共有範囲、一時停止中の写真送り、不具合報告とリセットの確認文も照合します。再起動の検査には同梱画像と専用の一時保存先を使います。端末を指定する場合は `xcrun simctl list devices available` で識別子を確認し、`SIMULATOR_ID=識別子 make simulator` を実行します。
3. `make release` で実機向けに署名なしでビルドし、arm64、4言語の表示名と写真の閲覧と追加の目的文、画面の翻訳ファイルを検査します。この成果物だけでは端末にインストールできません。
4. 実機で試す場合はXcodeにApple Accountを追加し、開発用のiPhoneを接続します。`App/Signing.secrets.xcconfig` に `DEVELOPMENT_TEAM = 自分のチームID` を記入します。`App/TinyHikers.xcodeproj` を開き、TinyHikersと接続したiPhoneを選んで実行します。ターミナルでは `xcrun devicectl list devices` で識別子を確認し、`DEVICE_ID=識別子 make device` で署名付きのビルド、導入、起動を行えます。
5. 実機では写真の選択、オフラインでの解析、縦横の向き、長時間の再生、写真閲覧の全件許可・限定許可・拒否と、写真追加の許可・拒否、共有先での再生、原本の保持を確認します。[30枚の評価](../specifications/verification.md#被写体と経路)は見本と分け、集計結果だけを記録します。

チームID、端末識別子、署名ファイルをコミットしないでください。CIは署名なしのビルドまで実行します。ストアへの配布や価格の設定は行いません。

シミュレータでVisionが起動できない場合は、色の境界が明瞭な写真で自動登山を確認します。複数の被写体から足場を作る処理と自動成功率は、Visionが動くMacと実機で確認してください。

### 検査を選ぶ

修正中は対象を絞り、提出前に影響範囲の検査を行います。

| 確認する内容 | コマンド |
|---|---|
| 文書・設定・要件の対応 | `make docs` |
| Swiftの処理とカバレッジ | `make test` |
| 配布版の単体テストと過去の診断ファイルの保護 | `swift test -c release --disable-xctest` |
| 特定の画面操作 | `make simulator UI_TESTS="TinyHikersUITests/LaunchTests/testLivePlay"` |
| すべての画面操作 | `make simulator` |
| 実機向けの未署名ビルド | `make release` |
| 開発中のDebug版の実機起動 | `DEVICE_ID=識別子 make device` |
| [検証候補](release.md)の署名付きRelease版の実機起動 | `DEVICE_ID=識別子 make device-release` |
| 文書、書式、型、単体テスト、検証手順、Mac版のReleaseビルド | `make check` |

失敗した操作は修正後に同じ条件で確認します。再実行だけで成功した場合は原因未特定として記録します。
ソース、設定、入力、実行環境が同じで結果を確認できる検査は再利用できます。CIでは常に全件を検査します。

#### シミュレータで検証する

`UI_TESTS` にはテストの識別子を空白で区切って指定します。

```sh
make simulator UI_TESTS="TinyHikersUITests/LaunchTests/testOpeningAndSamples TinyHikersUITests/LaunchTests/testPhotoSurvivesSamplesAndReset"
```

指定したテストが実行されなかった場合は失敗します。指定を省略した場合とCIでは、すべてのUIテストを実行します。
全件の検査では、[必須のUIテスト](../../App/UITests/required.txt)が1件でも欠けると失敗します。必須の操作を追加したり、テスト名を変えたりしたら、この一覧も更新してください。
端末を指定しない場合は、利用可能な最新のiOSの先頭のiPhoneを使います。
同じMacの同じ利用者が別のworktreeで同じ端末を指定した場合は、先に始めた検証が終わるまで待ちます。
待機上限は `SIMULATOR_LOCK_TIMEOUT` で秒単位に指定します。既定は600秒、0なら使用中にすぐ終了します。
異なる端末は並行して検証できます。初期設定済みの端末を優先し、終了時は今回起動した端末だけを停止します。

操作後の待機が長い場合は、対象のテスト結果を `.build/runs/<実行ID>/ui.xcresult` から選び、診断ログを取り出します。

```sh
xcrun xcresulttool export diagnostics --path "対象の.xcresult" --output-path "出力先の新しいディレクトリ"
```

`Session-*.log` で、アプリの応答を待つ時間と、タイムアウト後に診断情報を収集する時間（`getting spindump`）を分けて確認します。
応答が届いた時刻（`Got event loop idle reply`）をアプリ側のログと照合します。

#### Macで動作を確認する

手動で試す場合は `make run` で起動します。
自動検証では `make preview-check PREVIEW_CHECK=./検査用プログラム` を使います。
実行ファイルは環境変数 `PREVIEW_PID` で検証用アプリのプロセスIDを受け取り、画面が使える状態になったことを確認してから操作します。
検証用アプリは保存済みの遊び場を開きません。検査の成功、失敗、中断のいずれでも、このアプリだけを終了します。

### 生成物を探す

SwiftPMのキャッシュと開発用の出力は `.build/` に集約します。`products/` は通常版と検証用のMacアプリ、`derived/` は署名と用途ごとに分けたXcodeの作業場所、`runs/` は実行ごとの記録です。各コマンドが表示した実行IDで結果を照合します。端末の排他制御はすべての作業場所で共有します。

Macのテストでは `unit.log` と `coverage.json`、シミュレータでは `ui.xcresult` と取得できた場合に `ui.jsonl` が残ります。`make diagnose-test` は直近の検査だけを読みます。特定の実行を調べるときは `make diagnose-test RUN_ID=実行ID` を使います。アーカイブとdSYMはキャッシュを片付ける前に非公開の保管先へ移します。

### テストとカバレッジ

`make test` はSwift Testingで写真の向き、足場、行動、操作、配置の復元、最大240コマの時刻、動画と記念写真の一致を検査します。
行カバレッジの下限は足場・行動90%、描画85%、画像・動画処理80%、編集状態85%、対象全体85%です。未計測のファイルがある場合も失敗します。
SwiftUIの画面、OSの共有・保存画面、音声再生は操作で検証します。これらを含む `Sources` 全体の数値も別に表示します。

### 要件から関連箇所を探す

`ruby scripts/check_docs.rb FR-003` を実行すると、要件の状態と要件表、設計、検証条件の位置が表示されます。

### 不具合を調べる

配布版（Release）の報告でわかるのは、本人が選んだ不具合の種類とアプリのバージョンだけです。アプリは診断履歴を作らず、OSログに出力しません。提供された情報を手がかりに、見本や合成データを使って開発版（Debug）で再現してください。

次のコマンドは開発版の調査に使います。配布版は以前の診断ファイルに触れないため、同じ端末に開発版の履歴が残っている場合があります。記録の時刻とビルドを確認してください。不要な履歴は開発版の「不具合を報告」から「記録を削除」で消せます。

| 対象 | コマンド |
|---|---|
| Macでリアルタイムに読む | `make logs` |
| Macの最近の履歴 | `make diagnose` |
| 起動中のシミュレータ | `make diagnose-simulator` |
| 接続した開発用iPhone | `DEVICE_ID=識別子 make diagnose-device` |
| 単体テストとシミュレータのUI検査 | `make diagnose-test` |

コマンドはGitの対象外である `.build/runs/<実行ID>/diagnostics/` にJSONと時系列のテキストを保存します。Macや端末からの取得では直近7日分が対象です。壊れた行は内容を表示せずに除きます。
取得に失敗したときは、前回の結果に `.previous` が付きます。今回の証拠として使わないでください。次の取得が成功すると前回分は消えます。調査後に不要な資料を削除してください。
複数のシミュレータが起動中なら `SIMULATOR_ID=識別子` を指定します。UI検査は `-volatile-world` で見本だけを使い、履歴も分けます。取得するときは `UITEST=1` を付けます。
実機はロックを解除し、`make device` でインストールしたDebug版を使います。購入者の端末から自動で取得する機能はありません。

`make simulator` は必要なときだけ端末を起動し、今回の検査で更新された履歴を取得してから元の起動状態に戻します。
`make diagnose-test` は最新のテスト結果と、同じ名前の `.jsonl` から検査の開始・終了時刻に収まる直近50件をまとめます。期間や履歴を確認できなければ、検査結果だけを出力します。複数のテストを含む場合は、失敗した操作の時刻と照合してください。

開発端末から取得した履歴を次の手順で調べます。

1. 現象の時刻、版、ビルドを確認します。対象の `session` で `sequence` を順に読み、`operation` が同じ処理を追います。写真を開く操作は `photoStarted` から始まり、保存が終わると `saved` と `committed` が続きます。輪郭を調べた場合は `terrainReady`、読み込めない記録の置き換えを確認した場合は `recoveryRequested` が残ります。取り消しや失敗は `cancelled`、`photoFailed`、`saveFailed` で確認できます。
2. `event` と `reason` をコードから検索します。例えば `restoreMissing` は保存なし、`restoreFailed` と `manifestDecode` は保存内容を解釈できなかったことを示します。
3. ゲーム内では `details.tick` と `actor`、`related`、`previousFloor`、`floor` を照合します。`kind` はKindの名前です。見本の `seed` は64ビット整数のまま扱います。
4. テスト失敗時は `.build/runs/<実行ID>/unit.log` または同じ実行IDの `ui.xcresult` を確認し、必要ならXcodeで添付画面を開きます。実機からの報告とテスト結果の原本は公開しません。
5. 処理が遅い場合はInstrumentsのSignpostsでRestore、Checkpoint、Photo analysis、Terrain、Encodeの区間を比較します。クラッシュは配布時のアーカイブを使ってXcode Organizerで該当箇所を確認します。

容量の上限に達すると、直近の動きに加えてそれ以前の見本や操作、失敗などが優先的に残ります。連番の飛びは記録が抜けている箇所です。該当する処理がなかったとは判断できません。

`updatesResumed` はメニューやダイアログなどで意図的に更新を止めた後の再開です。`slowUpdate` はそれ以外の250ミリ秒を超える更新間隔で、単独ではフリーズの証拠にはなりません。
`LONG_RUN=1 swift test --disable-xctest --filter diagnosticsDoNotAlterSeededSimulation` で、最大人数と道具数での30分相当を固定乱数で比較できます。実機での発熱は別途確認します。

### 変更を提出する

作業ブランチで対象の設計と検証条件を一緒に更新します。要件の状態を変更するときは、状態名をリンクにして、
そのIDを含む開発記録またはこのリポジトリのプルリクエストを参照してください。
検査を再実行して、公開するファイルを選んでステージした後に次のコマンドで確認します。

```sh
git diff --cached --check
git diff --cached
```

ファイルの内容を確認してからコミットし、`develop` 宛てのプルリクエストを作成します。変更した要件、検証結果、未確認事項を記載してください。
先行する変更が入った場合は `git fetch origin` と `git merge origin/develop` で取り込み、双方の変更が残っていることを確認して再検査します。
最新のPRで `checks` が成功し、指摘を解消したらスカッシュマージします。取り込み後は `develop` の `post-merge` の結果を確認します。

CIのXcodeは[検査設定](../../.github/workflows/checks.yml)の `DEVELOPER_DIR` で指定します。手元と結果が異なるときは、`make doctor` の出力とシミュレータの機種・OSを照合します。
安定版への取り込みは[リリース手順](release.md)に従います。

## 期待結果

同梱の写真とドット絵はSwiftPMのリソースです。Mac版は `.build/products/release/フォトコトコ.app` に作成されます。起動後は[使い方](usage.md)に沿って操作します。
アイコンの原本は [Photokotoko.png](../../App/Assets.xcassets/AppIcon.appiconset/Photokotoko.png) です。iPhone版はXcodeで取り込み、Mac版はビルド時に同じ画像からICNSを生成します。
取得直後は `git status --short` に変更が表示されません。文書検査は `Documentation checks passed.`、検査スクリプトのテストは `Requirement checks passed.` と表示され、終了コードは `0` になります。

検査は必須文書、見出し、Markdownの相対リンク、要件IDと参照先の対応、開発記録の日付と一覧への登録、YAMLの構文、空白や改行を確認します。
また、公開対象に含めたくないファイル名、秘密鍵の形式、個人環境のパスなどを検査します。
外部リンクの到達性、根拠の内容、未登録の秘密情報までは判定できません。検査は作業中のファイルを読むため、ステージした内容との差も確認してください。

## 問題発生時の対応

| 症状 | 対処 |
|---|---|
| GitまたはRubyのバージョンが表示されない | 利用環境に対応するGitとRubyを導入し、コマンドの検索パスを確認します。 |
| 文書やリンク先が見つからない | パスの大文字と小文字、リンク元からの相対位置、参照先の見出しを確認します。 |
| 要件の参照に問題がある | 要件表のIDとリンク先の `**対象要件**` を照合します。状態を変更したときは証拠となる開発記録かPRも確認します。 |
| 開発記録の形式に問題がある | [開発記録の命名規則](../engineering-log/README.md)と日付を確認します。 |
| YAMLや空白の検査が失敗する | 指摘箇所の字下げ、行末の空白、改行を修正します。 |
| 非公開情報の候補が検出される | 公開対象から外し、必要なら[非公開の報告手順](../../SECURITY.md)で管理者に連絡します。 |

修正後は同じ検査を再実行してください。CIでも同じコマンドを使用します。
