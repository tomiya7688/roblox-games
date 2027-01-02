# AGENTS.md（Codex 固有ルール）

共通ルール（日本語・ブランチ運用・テスト・アート品質）は `docs/RULES.md` を参照すること。共通側の正本は `docs/RULES.md` にあり、このファイルには Codex 固有の運用だけを書く（正本表は `docs/RULES.md`）。

## スコープ
- このファイルには Codex 固有の運用ルールのみを書く。
- Claude 固有の指示（`CLAUDE.md` / `.claude/`）はここには混ぜず、従わない。

## 進め方
- 実装前に既存テストと設計書（`docs/superpowers/specs/`）を確認する。
- 純粋な Luau で書けるロジックから優先して実装・テストする（正本: `docs/RULES.md`「効率的な進め方」）。
- 変更後は対象ゲームのテストを実行し、通ったことを確認してから `main` へコミット・push する。テストの回し方と所要時間は `docs/RULES.md`「テストの回し方」を見る。
