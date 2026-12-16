# 文書案内

アプリは設計段階です。現在実行できるのはリポジトリの検査です。

**最初の試作は FR-004 の登山演出です。** [写真3枚の演出案](specifications/experience.md#登山の演出)から始め、
[入力と出力](specifications/architecture.md#初回試作)、[試作の判断基準](specifications/verification.md#試作の進め方)の順に確認してください。

| 目的 | 最初に読む文書 | 確認できること |
|---|---|---|
| 製品の範囲を決める | [要件定義](specifications/requirements.md) | 初版に含める機能、制約、検証状況 |
| 隊員の動きを考える | [体験設計](specifications/experience.md) | 写真を選んでから登頂するまでの流れ |
| 処理を実装する | [技術設計](specifications/architecture.md) | 処理の分担、入出力、失敗時の動作 |
| 試作を評価する | [検証設計](specifications/verification.md) | 写真の選び方、合格条件、記録項目 |
| 変更を公開・保守する | [開発・運用設計](specifications/lifecycle.md) | 自動化の範囲、公開判断、問題発生時の対応 |
| 判断の経緯を調べる | [開発記録](engineering-log/README.md) | 当時の仮説、判断の根拠、残課題 |
| 検査を実行する | [開発ガイド](guides/development.md) | 必要な環境、コマンド、失敗時の対処 |

## 文書の使い分け

- [Specifications｜要求仕様・設計書](specifications/README.md)には、現在の方針と要件ごとの達成状況を記載します。
- [Engineering Log｜開発記録](engineering-log/README.md)には、調査や試作の経緯を日付ごとに残します。
- [Guides｜開発・利用ガイド](guides/README.md)には、動作を確認した手順を掲載します。

AIエージェントは[作業規則](../AGENTS.md)を先に確認してください。
例として、経路生成を変更する場合は、要件表の `FR-003` から設計と検証条件を開き、影響のある手順と記録だけを更新します。
