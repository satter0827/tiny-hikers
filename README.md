# フォトコトコ - 写真を歩くこびと

<img src="App/Assets.xcassets/AppIcon.appiconset/Photokotoko.png" width="112" height="112" alt="写真のふちから赤い帽子のこびとが踏み出すフォトコトコのアイコン">

つまんで遊ぶドット絵の箱庭ゲーム

**うちの猫の耳に、テントが立った。**

写真を選ぶと、ドット絵のこびとたちがその上をトコトコ歩き出します。転がるおにぎりを追いかけたり、犬の頭に橋をかけて渡ったり。
隊員をひとりつまみ上げると、仲間までぶら下がることがあります。
おもしろい瞬間は「撮影」から最大8秒の動画や写真に残せます。

## 開発状況

iOS 18以降のiPhoneとmacOS 15以降のMacに対応する買い切りアプリの開発版です。ストアではまだ配信していません。
Macではリポジトリのルートで `make run` を実行してください。初回は猫の写真で遊べます。
「写真」で自分の写真を選び、「隊員」「道具」で仲間や遊び道具を増やせます。詳しくは[遊び方](docs/guides/usage.md)をご覧ください。

| 知りたいこと | 読み始める場所 |
|---|---|
| 写真を選ぶと何が起きるか | [隊員の行動](docs/specifications/experience.md#隊員の行動) |
| 動作をどう確かめるか | [検証の進め方](docs/guides/development.md#動作を確認する) · [購入動機の検証](docs/specifications/verification.md#購入動機) |
| 仕様を変更し、検査するにはどうするか | [文書案内](docs/README.md) · [開発ガイド](docs/guides/development.md) · [AIエージェントの作業規則](AGENTS.md) |

## 公開範囲と利用条件

このリポジトリは公開された商用プロジェクトです。利用条件は [LICENSE](LICENSE) に記載しています。
[GitHubの利用規約](https://docs.github.com/ja/site-policy/github-terms/github-terms-of-service)で認められる閲覧やフォーク、法令で認められる利用を除き、文書やコードなどの複製、改変、再配布、製品への転用には権利者の事前の書面による許可が必要です。

不具合の報告に個人の写真を添付しないでください。セキュリティ上の問題は[非公開の報告手順](SECURITY.md)に従ってください。
