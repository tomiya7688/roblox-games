# roblox-games

Roblox 用ゲームをまとめるリポジトリ。

## 収録ゲーム

### 1. おばけ収集ゲーム（ルート: `src/`, `tests/`, `art/`）
- 設計書: `docs/superpowers/specs/2026-12-25-ghost-collector-design.md`
- 決定メモ: `docs/notes/ghost-game-decisions.md`
- 進捗:
  - 第1段階（ワールド1、ライト、吸引、引っ張り合い、在庫、保存、図鑑、仲間5匹、エモート連動）のコード・テスト実装済。
  - 第2段階の一部: 純粋な Luau の1対1トレード（`src/shared/Trade.luau`）と単体テストを追加済。
  - Roblox 実機確認チェックリスト: `docs/notes/phase1-check.md`
  - アート進行表: `art/README.md`
  - 次: 実機確認、第2段階残り（通貨・ガチャ・課金・地域制限）

### 2. アイテム有り4目並べ対戦（`games/connect4/`）
- 設計書: `docs/superpowers/specs/2026-12-25-connect-four-design.md`
- 構成メモ: `games/connect4/ARCHITECTURE.md`
- バランスメモ: `docs/notes/connect4-balance.md`, `docs/notes/connect4-best-deck.md`
- 進捗:
  - 第1段階（盤・ルールエンジン・100アイテム・検証器・シミュレータ・思考CPU・バランス調整・初期デッキ）完了。
  - 純粋な Luau の対局進行・経済層（`Match`, `Gacha`, `Profile`, `Tables`）と単体テストを追加済。
  - 通信定義・サーバー側（`Remotes`, `Inventory`, `MatchService`, `Main.server`）を追加済。
  - クライアント UI（`BoardView` 全100アイテム対象選択対応、`DeckBuilder`, `GachaView`, `Main.client`）を追加済。
  - 次: `build/connect4.rbxlx` を Studio で開いてプレイテスト・見た目調整・スクショ確認。

## 開発ルール・テスト
- 共通ルール: `docs/RULES.md`
- Claude 固有ルール: `CLAUDE.md` / `.claude/`
- Codex 固有ルール: `AGENTS.md` / `.codex/`（`.codex/` は未設置）
- ルール見直しメモ: `docs/notes/rules-review.md`
