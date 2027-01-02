# 共通開発ルール（エージェント非依存）

このリポジトリの共通ルールです。ツール固有のルールは以下に閉じ込めます。

- Claude固有（モデル使い分け、フック、並列サブエージェント数、`SendUserFile` 等）: `CLAUDE.md` / `.claude/`
- Codex固有（Codexの運用・設定）: `AGENTS.md` / `.codex/`（`.codex/` は未設置。いまあるのは `AGENTS.md` のみ）

## 正本（同じことを2箇所に書かない）

| 知りたいこと | 正本 |
|---|---|
| 話し方・ブランチ・進め方・検証環境・アート品質 | `docs/RULES.md`（このファイル） |
| モデル使い分け・並列数・フック・アートの常時レーン | `CLAUDE.md` / `.claude/` |
| Codex 固有の運用 | `AGENTS.md` |
| アートの進み具合・次に直すこと | `art/README.md` |
| ゲームの設計 | `docs/superpowers/specs/` |
| 実装計画 | `docs/superpowers/plans/` |
| バランス・決定メモ | `docs/notes/` |
| ゲームごとの構成 | `games/connect4/ARCHITECTURE.md` |

- ルールを足すときは正本に1回だけ書き、他のファイルには参照（`docs/RULES.md` を見る）だけを書く。
- 迷ったらこの表に戻る。

## コミュニケーション
- ユーザーとは日本語で話す。

## ブランチ運用
- `main` を正本とし、`local/main` と `origin/main` を常に最新・一致させる。
- 別ブランチやworktreeに分散した実装を残さず、検証でき次第 `main` へマージ・push する。
- 不要になった作業ブランチは整理前に履歴が `main` に含まれていることを確認する。

## 効率的な進め方
- ユーザーから「次」と言われたら、確認待ちで止まらず、オフラインで完結・検証できる範囲をできるだけまとめて進める。
- 純粋な Luau（Roblox API を使わないモジュール）でルール・経済・状態遷移を切り出し、ローカルの Luau CLI / Lune で自動テストしてから Roblox 側とつなぐ。
- 仕様・手順・ルールは、実際に進めて気づいた問題に合わせてその都度シンプルに更新する。
- テストは「速い確認 → 全件」の順で回す（下の「テストの回し方」）。局所的な変更のたびに全件を待たない。
- 速い確認は該当 spec だけ。区切りがついたら全件を回し、落ちたら該当 spec に戻る。
- 同じ手順を2つのファイルに書かない。重複を見つけたら正本に寄せて、もう片方は参照にする。
- 環境の差（Windows / Linux、入っている道具）はルールに事実として書き、無い道具を前提にした手順を「済み」にしない。

## 開発・検証環境
- この Windows 環境には Roblox Studio がインストール済み（`RobloxStudioBeta.exe`）。Studio を起動して MCP が接続されたら、実機での確認・作成にもそのまま利用できる。
- **connect4**（`games/connect4` で実行）:
  - bash: `tools/luau.sh tests/run.luau`
  - PowerShell (Windows): `./tools/luau.ps1 tests/run.luau`
  - アイテム検証: `tools/luau.sh tools/validate.luau` / `./tools/luau.ps1 tools/validate.luau`
  - luau CLI は `games/connect4/.bin/` に自動取得する（版は 0.751 固定、git管理外）。
- **おばけ収集ゲーム**（リポジトリルートで実行）:
  - `lune run tests/run`（`tests/run.luau` は `@lune/fs` を使うため Lune が必要）
  - この Windows 環境には Lune が未導入（2027-01-02 時点で `where.exe lune` が失敗する）。導入するまでおばけ側のテストは実行できない。実行していないテストを「通った」と書かない。

## テストの回し方（実測メモ 2027-01-02 / Windows / luau 0.751）

- connect4 は **spec を1本ずつ直接実行できる**（`games/connect4` で `./tools/luau.ps1 tests/<name>.spec.luau`）。
  - **注意**: `lib.test` は失敗を例外にせず集計だけするので、spec の直接実行は**失敗しても終了コードが 0**。出力に `FAIL` が無いことを目で確認する。合否を終了コードで見たいときは `tests/run.luau` を使う。
- connect4 の `tests/run.luau` は**手動登録式**。spec を足したら `run.luau` に1行足す（足し忘れ＝未実行）。おばけ側の `tests/run.luau` は `tests/*.spec.luau` を自動探索するので追記不要。
- かかる時間（1本ずつ直接実行して計測）:
  - 重い: `legality.spec` 約1分（全100アイテム×24シード×4目禁止あり/なし）、`validate.spec` 約11秒、`fuzz.spec` 約2.4秒、`ai.spec` 約1.6秒、`sim.spec` 約1.2秒
  - 軽い（1秒未満〜1秒弱）: `board` `effects` `engine` `items` `view` `match` `gacha` `profile` `tables`
- 全件（118件、2027-01-02 実測 118 passed / 0 failed）は約1分かかる。**局所変更では軽い spec だけを回し、区切りで `tests/run.luau` の全件を回す**。全件で落ちたら該当 spec に戻る。
- 変更がドキュメントだけなら、テストは前回の全件結果（118 passed / 0 failed）を根拠にしてよい。コードを触ったら必ず回す。

## アート品質ルール（おばけ収集ゲーム）
- **ちゃんと「おばけ」に見えること。虫に見えるものは不可。** 脚のような棒や突起、体節のような球の積み重ねを使わない。頭から裾まで一続きの滑らかなシルエットで、浮いて見せる。
- ドット絵を先に作り、3Dはそのドット絵を見本にする。
- 体の側面はまっすぐな筒にしすぎず、ふわっと柔らかい曲線にする（裾もふわっと）。3Dに横じまを出さない。
- つるつるでコンクリートに見えるのは不可。布や霊らしい柔らかいひだ、縁の淡い光、裾の透け感を出す。
- しおれて見えるのは不可。腰をくびれさせず、頭から裾へ自然に広げ、空気をはらんで浮くふくらみにする（お腹だけのふくらみも不可）。
- 目や口は `art/ref/kadoka/`（git管理外、コミットしない）を参考に、おばけごとにバリエーションを付ける。メガネは目そのものに見えないようにする。
- 進み具合は `art/README.md` に追記する。


## 作品の管理範囲
このリポジトリの設計書・Issue・実装はRobloxで制作する作品・版のみを対象とする。itch.io等の非Roblox版や非Roblox専用ゲーム案はmy-memory等の別管理とし、ここに設計課題やIssueを作成しない。複数プラットフォーム採用作品もRoblox版の範囲に限定する。
