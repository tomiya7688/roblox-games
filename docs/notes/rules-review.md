# ルール見直しメモ（2027-01-02）

既存ルールを消さずに読み直し、効率的な部分と非効率的な部分を切り分けた記録。

## 効率的なので維持したいこと

- 純粋な Luau を先に切り出して CLI でテストする進め方（実機不要・高速）。おばけ 11 spec / connect4 14 spec が同じ形で乗っている。
- connect4 の luau CLI 自動取得（`tools/luau.sh` / `tools/luau.ps1`、版 0.751 固定、`.bin/` は git管理外）＝ 環境差を吸収できている。
- おばけ側 `tests/run.luau` は `tests/*.spec.luau` を自動探索（spec 追加時の登録が不要）。
- ルールの3分割（共通 `docs/RULES.md` / Claude `CLAUDE.md` / Codex `AGENTS.md`）。
- `main` 正本の運用で履歴が一直線（`git log` 確認済み）。

## 非効率・食い違い（実測）

| # | 内容 | 根拠 |
|---|---|---|
| 1 | おばけ側のテストがこの環境で実行できない | `where.exe lune` が失敗（Lune 未導入）。`docs/RULES.md` の手順だけが残っている |
| 2 | `legality.spec` が1本で約1分 | 全100アイテム × 24シード × 4目禁止あり/なしの合法手比較（`check(Items.defs, 40)`） |
| 3 | `validate.spec` が約11秒 | 100アイテムの検証をテスト内で再実行している |
| 4 | connect4 の `tests/run.luau` が手動登録式 | spec を足しても1行足し忘れると黙って未実行。おばけ側の自動探索と不統一 |
| 5 | spec 直接実行は失敗しても終了コード0 | `lib.test` が失敗を握って集計だけする。`summary()` は `run.luau` でしか呼ばない |
| 6 | ルールの二重定義 | 純粋Luau優先＝`RULES.md` と `AGENTS.md`、`art/README.md` 追記＝`RULES.md` と `CLAUDE.md` |
| 7 | 順序の矛盾 | 「ドット絵を先に作り、3Dはそのドット絵を見本にする」（`RULES.md`）と「ドット絵とモデリングを同時並列」（`CLAUDE.md`） |
| 8 | Linux 前提の記述 | `CLAUDE.md` の dot_editor パスが `/home/user/...`（この Windows 環境の実体は `E:\projects\dot_editor`）。`.claude/settings.json` のフックも `cat` 前提 |
| 9 | 残ブランチ | `claude/optimistic-pasteur-nmxv6h` が local / remote 両方に残存（`main` に包含済み） |
| 10 | 案内先が無い | `RULES.md` / `README.md` が `.codex/` を案内しているが未設置 |

## 今回やったこと（既存の記述は消していない）

- `docs/RULES.md`
  - 「正本」表を追加し、重複していた記述は正本側に寄せて他は参照にした（#6）。
  - 「テストの回し方（実測メモ）」を追加（#2, #3, #4, #5 と所要時間）。
  - おばけ側テストが Lune 未導入で実行できない事実を明記（#1）。
  - `.codex/` が未設置である旨を明記（#10）。
- `CLAUDE.md`
  - 3D は完成済みドット絵を見本にできるときだけ並列、見本が無ければドット絵レーンを先に終わらせる、と明記（#7）。
  - dot_editor の Windows パス `E:\projects\dot_editor` を追記（#8）。
- `AGENTS.md`
  - 重複していた「純粋 Luau 優先」を `docs/RULES.md` 参照に変更（#6）。
- 残ブランチ `claude/optimistic-pasteur-nmxv6h` は `main` に包含済みを確認してローカル削除（#9）。リモートは `git push origin --delete claude/optimistic-pasteur-nmxv6h` で消せる。

## 次に効率化するなら（未実施の提案）

1. `legality.spec` と `validate.spec` を「軽い確認」と「全件」に分ける（シード数・ゲーム数を引数や環境変数で絞れるようにして、普段は数秒で回す）。
2. connect4 の `tests/run.luau` を自動探索にする（おばけ側と同じ方式。`@lune/fs` 無しで `luau` CLI から使える形にする必要あり）。
3. spec 単体実行でも失敗を終了コードに反映する薄いランナーを用意する（`luau tests/run.luau board` のように名前で絞れる形）。
4. Lune を導入するか、おばけ側 `tests/run.luau` の `@lune/fs` 依存を外して luau CLI でも回せるようにする。
5. `.claude/settings.json` のフックを Windows でも動く書き方にする（`cat` 依存をやめる）。
