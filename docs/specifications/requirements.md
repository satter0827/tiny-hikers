# 要件定義

## 目的

ペットやおやつの写真を、小さな隊員たちが暮らす遊び場にする。指先でちょっかいを出して、思いがけない瞬間を家族や友人に見せられるようにする。

## 対象範囲

iOS 18以降のiPhoneとmacOS 15以降のMacで、写真1枚、隊員0〜12人、道具0〜24個を扱う。
初回は猫の見本を使う。アカウント登録、投稿サービス、外部の画像生成API、定期的なコンテンツ配信は設けない。
販売方式は買い切りとする。300円は[購入動機の検証](verification.md#購入動機)に用いる仮価格とする。

## 仕様

| ID | 達成したいこと | 状態 | 設計 | 検証条件 |
|---|---|---|---|---|
| FR-001 | 起動時から遊べて、自分の写真に隊員を移せる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [写真の選択](experience.md#写真の選択) | [選択と取消](verification.md#選択と取消) |
| FR-002 | 複数の被写体の上側の輪郭を同時に使える | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [被写体の抽出](architecture.md#被写体の抽出) | [被写体の選択](verification.md#被写体の選択) |
| FR-003 | 足場を描き足したり、1本ずつ消したりできる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [経路の生成](architecture.md#経路の生成) | [経路の生成と修正](verification.md#経路の生成と修正) |
| FR-004 | 隊員が歩く、休む、遊ぶなどの行動を自分で選び続ける | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [隊員の行動](experience.md#隊員の行動) | [隊員の行動](verification.md#隊員の行動) |
| FR-005 | 撮影時点から最大8秒さかのぼり、動画や好きなコマを保存・共有できる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [出力](architecture.md#出力) | [保存と共有](verification.md#保存と共有) |
| FR-006 | 隊員や道具を追加し、つまんで動かし、しまえる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [遊び場の操作](experience.md#遊び場の操作) | [遊び場の操作](verification.md#遊び場の操作) |
| FR-007 | 再起動後に前回の写真と配置から再開できる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [再開](architecture.md#再開) | [再開と初期化](verification.md#再開と初期化) |
| NFR-001 | 写真の解析と合成を端末内で完結させる | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [データの扱い](architecture.md#データの扱い) | [写真の保護](verification.md#写真の保護) |
| NFR-002 | 保存や取消の成否にかかわらず原本を保持する | [実装済み](../engineering-log/2026-12-16-playground-review.md) | [データの扱い](architecture.md#データの扱い) | [写真の保護](verification.md#写真の保護) |

## 検証方法

「計画中」から状態を変えるときは、状態名から該当する開発記録かこのリポジトリのプルリクエストへリンクする。
実装や条件が変わった場合は対象の要件を再評価する。試作で一部を確認した段階では、初版の要件は「計画中」のままにする。

| 状態 | 判断基準 |
|---|---|
| 計画中 | 実現したい振る舞いと検証条件が定まり、実装が完了していない |
| 実装済み | 対象の振る舞いを実装し、受け入れ条件の一部が未確認である |
| 検証済み | 対象バージョンで受け入れ条件を満たし、結果の参照先がある |
| 保留 | 着手や継続を見送り、理由と再検討の条件を記録している |

## 関連文書

[開発・運用設計](lifecycle.md)で要件を変更する手順と判断の分担を定める。
