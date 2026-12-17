# フォトコトコ - 写真を歩くこびと

<img src="App/Assets.xcassets/AppIcon.appiconset/Photokotoko.png" width="112" height="112" alt="写真のふちから赤い帽子のこびとが踏み出すフォトコトコのアイコン">

つまんで遊ぶドット絵の箱庭ゲーム

[遊び方](docs/guides/usage.md) · [English](docs/guides/usage.en.md) · [繁體中文](docs/guides/usage.zh-Hant.md) · [한국어](docs/guides/usage.ko.md)

**うちの猫の耳に、テントが立った。**

写真を選ぶと、ドット絵のこびとたちがその上をトコトコ歩き出します。転がるおにぎりを追いかけたり、犬の頭に橋をかけて渡ったり。
シーソーの片側にこびとを乗せ、反対側にボールを落としてみてください。飛びすぎて写真の下に消えたら、今度はどこから帰ってくるでしょう。
飛んだ瞬間を見逃しても、「リプレイ」で直前の最大8秒を見返せます。お気に入りのひとコマを写真にしたり、ひと続きの動きを動画にしたりできます。

## 開発状況

iOS 18以降のiPhoneとmacOS 15以降のMacに対応する買い切りアプリの開発版です。ストアではまだ配信していません。
Macではリポジトリのルートで `make run` を実行してください。初めて開くと、白い枠の上で3人のこびとが遊んでいます。
こびとをつまんだり、枠の中の「写真を選んで遊ぶ」から自分の写真に連れていったりできます。日本語・英語・繁体字中国語・韓国語に対応し、日本語以外では「Photokotoko」と表示します。

開発の基準は `develop` です。シミュレータで検査した変更をまとめ、iPhoneでの確認後に `main` に取り込みます。
正式公開した版にはタグとGitHub Releaseを作り、[変更履歴](CHANGELOG.md)に内容をまとめます。

| 知りたいこと | 読み始める場所 |
|---|---|
| 写真を選ぶと何が起きるか | [こびとの行動](docs/specifications/experience.md#隊員の行動) |
| 動作をどう確かめるか | [検証の進め方](docs/guides/development.md#動作を確認する) · [購入動機の検証](docs/specifications/verification.md#購入動機) |
| 仕様を変更し、検査するにはどうするか | [文書案内](docs/README.md) · [開発ガイド](docs/guides/development.md) · [AIエージェントの作業規則](AGENTS.md) |
| 実機で確認した版を管理するにはどうするか | [リリース手順](docs/guides/release.md) |

## 公開範囲と利用条件

このリポジトリは公開された商用プロジェクトです。利用条件は [LICENSE](LICENSE) に記載しています。
[GitHubの利用規約](https://docs.github.com/ja/site-policy/github-terms/github-terms-of-service)で認められる閲覧やフォーク、法令で認められる利用を除き、文書やコードなどの複製、改変、再配布、製品への転用には権利者の事前の書面による許可が必要です。

[写真の取り扱いとお問い合わせ](docs/publication/README.md)をご確認ください。不具合の報告に個人の写真を添付しないでください。セキュリティ上の問題は[非公開の報告手順](SECURITY.md)に従ってください。
