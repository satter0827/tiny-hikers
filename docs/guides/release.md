# iPhoneで検証して安定版に取り込む

通常の変更は[開発ガイド](development.md)に従って `develop` に取り込みます。
ここでは、複数の変更をまとめて実機で確認し、`main` に取り込むまでの手順を説明します。検証中も次の開発を続けられます。

## 版とビルド番号を決める

公開バージョンは開発者が決め、ビルド番号は配布候補ごとに1つ増やします。初版は `1.0.0 (1)` です。MacとiPhoneは `App/Version.xcconfig` を共用します。初版の番号は設定済みです。次の配布候補から以下の手順を使います。

1. 作業中の変更がない最新の `develop` で `make prepare-release` を実行します。公開バージョンを変更するときだけ `make prepare-release VERSION=1.1.0` のように指定します。
2. 作成された作業ブランチで変更履歴と番号を確認し、通常のPRで `develop` に取り込みます。同じブランチで再度 `make prepare-release` を実行すると、指定済みの公開バージョンとビルド番号を維持します。別の候補が先に取り込まれた場合は最新の版から準備し直します。
3. 通常のビルドと実機での再検査では番号を変えません。アップロード済みの成果物を修正する場合は新しい番号を用意します。候補名の通し番号とビルド番号は別々に扱います。

## 候補を作る

1. [自動検査](https://github.com/satter0827/tiny-hikers/actions/workflows/checks.yml)に合格した `develop` のコミットを選びます。配布予定の版とビルド番号、[変更履歴](../../CHANGELOG.md)もこの段階で確認します。
2. 未コミットの変更がない作業場所で、候補ごとに新しいブランチを作ります。以下は最新の `develop` を使う例です。

```sh
git fetch origin
selected=$(git rev-parse origin/develop)
git switch --no-track -c release/1.0.0-rc.1 "$selected"
git merge --no-edit origin/main
git diff --exit-code "$selected" HEAD
```

3. マージが成功し、選んだコミットとのファイル差分がないことを確認します。競合や意図しない差分が残る場合は作業を止め、両方の変更を照合します。必要な修正は先に `develop` に取り込みます。
4. `git push -u origin HEAD` で候補を公開し、同じリポジトリの `main` 宛てにPRを作ります。選んだコミットと今回の確認項目を記載します。検証中の候補に次の機能を追加しません。

## 実機で確認する

[開発用の署名](development.md#動作を確認する)を検証用の作業場所に設定し、ペアリング済みのiPhoneを接続してロックを解除します。
普段の開発版と同じアプリを更新するため、残したいデータがある場合は削除や初期化を避けてください。

```sh
DEVICE_ID=識別子 make device-release
```

ビルドの前後で未コミットの変更がないことと、候補名とコミットが公開中の候補に一致することを確認します。
インストール前にRelease版の開発署名を検査します。署名を確認できない場合は実機確認用のビルドを一度だけ作り直し、再検査に失敗したらインストールを中止します。
アプリが起動したら、ターミナルに表示されたコミットとPRの最新コミットを照合します。
ホーム画面からも起動し、[検証設計](../specifications/verification.md)に沿って次の項目を確認します。

| 実施のタイミング | 確認する内容 |
|---|---|
| 毎回 | 起動、写真の選択と解析、写真の切り替え、再起動後の配置、こびとと道具の操作、リプレイ、保存と共有、原本の保持、今回の変更点 |
| 関連する変更時と配布前 | 写真の権限、旧版からの更新、保存データの保護、4言語とVoiceOver、30分間の発熱・メモリ・応答性、[写真30枚の評価](../specifications/verification.md#被写体と経路) |

PRのコメントに対象コミット、機種、iOS、アプリの版とビルド番号、項目ごとの結果、未確認事項を記録します。
端末識別子、署名情報、写真、診断ログは掲載しません。

### 修正が必要な場合

1. 承認を見送り、`develop` 宛ての修正PRで原因を直して回帰テストを追加します。
2. 修正の取り込み後、候補ブランチで `git fetch origin` を実行し、`git cherry-pick -x 修正コミット` で該当する修正だけを反映します。別の機能に依存して修正だけを取り込めない場合は、候補を作り直します。
3. 差分を確認してプッシュし、新しいコミットで自動検査と実機確認をやり直します。検証中に `main` が更新された場合も、最新の `main` を取り込んで差分を確認し、再検証します。

## 安定版に取り込む

1. PRの `checks` が成功し、指摘が解決済みで、今回必要な実機確認がすべて合格したことを確認します。
2. 開発者本人が [iPhone verification](https://github.com/satter0827/tiny-hikers/actions/workflows/device-verification.yml) で、候補名とコミットが一致する実行を開きます。`Review deployments` から `iphone-verification` を選び、`Approve and deploy` で承認します。この操作で記録するのは実機確認の結果です。ストアへの送信は行いません。
3. GitHubで承認処理が成功したらマージコミットで取り込みます。`main` の `post-merge` の結果を確認し、`git fetch origin` の後に `git diff --exit-code 検証済みコミット マージコミット` で差分がないことを確かめます。差分や検査の失敗があれば配布を保留します。

## 配布版を確認する

1. [公開用の案内](../publication/README.md)を4言語で確認し、公開したページと専用の連絡先を設定します。設定の変更も `develop` で行い、実機で確認した内容を `main` に取り込みます。
2. `make distribution-check` で設定を検査します。アプリ内とApp Store Connectから公開ページを開けること、案内と実際の動作が一致することを確認します。
3. 確認した最新の `main` で `make archive` を実行します。版、ビルド、署名、同梱した公開設定、dSYMのUUIDを検査したアーカイブとコミットを非公開で保管します。未署名ビルドや開発署名での実機確認には公開設定は不要です。
4. Xcode OrganizerのCustomからApp Store Connectへのアップロードを選びます。`Manage version and build number` と `TestFlight Internal Only` をオフにします。シンボルを含めてアップロードし、登録された版とビルドが一致することを確認します。
5. TestFlightの内部グループだけに配布します。本人のiPhoneで起動、写真選択、再開、作品の保存と共有、案内へのリンクを確認します。合格した同じビルドを審査に選びます。
6. ストアの説明と画像、作例の使用許可、年齢区分、価格、配信地域、サポート先、プライバシー申告を確認します。申請と公開は開発者本人が判断します。
7. 正式公開を確認したら、配布記録に残したコミットに `v1.0.0` のようなタグを付け、GitHub Releaseを公開します。配布日、版、ビルド、コミット、検証PRを照合します。候補とTestFlightだけの版にはタグを付けません。

[Appleの配布準備](https://developer.apple.com/documentation/xcode/preparing-your-app-for-distribution)と[内部テストの手順](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)を参照してください。公開後は[配布後の調査](../specifications/lifecycle.md#配布後の調査)に進みます。

## GitHubの設定を確認する

- 両ブランチで最新の取り込み先に対するGitHub Actionsの `checks` とレビュー指摘の解決を必須にします。個人開発のため通常のPR承認人数は0人です。
- `develop` はスカッシュマージ、`main` はマージコミットだけを許可します。`main` には環境 `iphone-verification` へのデプロイ成功も必須にします。
- 環境の対象は `release/*` ブランチに限定し、開発者本人を承認者にします。本人による承認を許可し、管理者による迂回は禁止します。署名情報は登録しません。
- Actionsは完全なコミットSHAで指定します。正式版のタグ `v*` は更新と削除を禁止します。GitHub Releaseは公開後にタグと添付ファイルを変更できない設定にします。
