# connect4 の土台

アイテム有り4目並べのルール部分。純粋な Luau（Roblox API・実行環境固有のAPIなし、文字列require）。ルールの出典は `docs/superpowers/specs/2026-12-25-connect-four-design.md`。

## 実行（`games/connect4` で）
| 目的 | コマンド |
|---|---|
| テスト | `tools/luau.sh tests/run.luau`（`lune run tests/run` でも可） |
| アイテム検査 | `tools/luau.sh tools/validate.luau`（`-a 1000` で場面数を増やす） |
| 部品と引数の一覧 | `tools/luau.sh tools/validate.luau -a ops` |
| 速度 | `tools/luau.sh tools/bench.luau -a 3000` |

`tools/luau.sh` は公式 luau CLI（版とハッシュ固定、`.bin/` に自動取得、`-O2 --codegen`）で実行する。lune より約1割速い。1プロセス1コアなので、大量対局は種を分けて複数プロセスで回す。CLI にはファイル入出力がなく、結果は `print` で出す。`require` されるファイルは必ず値を1つ返す。速さが要るファイルは先頭に `--!native` と `--!optimize 2`。

## モジュール（`src/shared/`）
| ファイル | 役割 |
|---|---|
| `Config` | 枚数・コスト上限などの数値 |
| `Rng` | 種つき乱数。`seed(n)` → 状態、`next(x)` → 次の状態（`x % n + 1` で使う）、`shuffle(list, x)` |
| `Board` | ビット盤。落下、4目・3目の判定、並べ替え |
| `Moves` | 列に落とす処理と、手番の制限 |
| `Effects` | 効果の部品と条件 |
| `ItemSet` | 定義を実行用にまとめる。対象の数え上げ |
| `Engine` | 対局の開始・合法手・適用 |
| `View` | 片方から見える情報だけ |
| `Deck` | デッキ検査、ランダムなデッキ |
| `Match` | 対局セッション進行（タイマー・連続時間切れ・切断・CPU対戦） |
| `Gacha` | ガチャ抽選・確率表示・重複返金・地域別直買い |
| `Profile` | 所持品・通貨・編成デッキ・戦績（不変データ） |
| `Validate` | アイテム検査 |
| `Items`, `itemDefs/*` | 定義データと初期デッキ |

## 対局（シミュレータ担当）
```lua
local set = ItemSet.build(Items.defs)                 -- 起動時に1回。コストを変えた定義の複製を渡してもよい
local s = Engine.new(set, deck1, deck2, seed, first?) -- deck = id 10個の配列。first は 1/2、省略で種から決まる
while s.over == 0 do
    Engine.apply(s, chooser(View.of(s, s.p)))         -- その場で書き換える
end
-- s.over: 1/2=勝者, 3=引き分け   s.why: "line" / "tiebreak"（盤が埋まった）/ "limit"（120手番の保険）
```
- 同じ引数と同じ行動なら、必ず同じ結果になる。デッキの検査は `Engine.new` ではせず、`Deck.check(set, ids)` → `ok, 理由`。
- `Deck.random(set, seed, minCost?, must?)` は必ず使えるデッキを返す。`must = {"bomb"}` で必ず入れる。
- 使ったカードは `Engine.decode(action)` で記録する。`s.used1/used2` は捨てたカードも含む。
- アイテム番号は `Items.defs` の並び順。`set.byId[id]` → 番号、`set.defs[番号]` → 定義。記録には id を使う。

## 行動は1つの数
1〜5=その列に置く、6=引く（`Engine.DRAW`）、7=何もしない（`Engine.PASS`、置ける列がないときだけ）、65536以上=アイテム（`番号*65536 + t1*256 + t2`）。`Engine.useAction` と `Engine.decode` で変換する。

`Engine.apply` 1回は1行動。手番を消費しないアイテムの後は `s.p` が変わらず `s.free == 1` になり、同じ人がもう1回選ぶ。手番の終わりを仮定せず、必ず `s.p` を見ること。休みでも同じ人が続く。

## AI担当
AI は `View.of(s, me)` だけを受け取る。本物の `s` を渡すとカンニングになる。
```lua
view.public           -- 盤・手番・制限・used など公開の状態（手札・山・rng はない）
view.hand, view.deck  -- 自分の手札と山の中身（山は並べ替え済みで順番は不明）
view.revealed         -- 自分の手札のうち、相手に知られているもの
view.enemyHandCount, view.enemyDeckCount, view.enemyKnown
local g = View.guess(view, seed, decks?)  -- 矛盾しない「ありうる状態」。Engine でそのまま先読みできる
```
`decks` は相手が使いそうなデッキの候補。合うものがなければ全アイテムから推測する。相手の実際のデッキだけを渡すと、中身を教えたことになる。seed を変えて複数回推測し、平均で選ぶとよい。

| 関数 | 用途 |
|---|---|
| `Engine.legal(s, noItems?)` | 合法な行動の配列。`noItems=true` は深い読み用で速い |
| `Engine.next(s, a)` / `Engine.clone(s)` | 複製して適用 / 複製だけ |
| `Engine.copyInto(to, from)` | メモリを確保しない複製。読みの深さごとに状態を使い回す |
| `Engine.winningCols(s, p)` | 置くだけで勝てる列（5ビット、ビット0=列1） |
| `Board.winCells(m)` | あと1個で4目になるマス（埋まったマスも混じるので空きと AND を取る） |

状態の中の配列（`hand1` など）は複製間で共有している。**直接書き換えず、`table.clone` して差し替える。**

盤: マス番号 = `(列-1)*6 + (段-1)`、ビット = `1 << マス番号`。列は左から、段は下から。`s.a`=プレイヤー1、`s.b`=プレイヤー2（両方立つ=にじ）、`s.stone`=石、`s.guard`=お守り、`s.fix`=落ちない、`s.t0/t1`=残り手番、`s.boom`=爆発。`Board.show(s)` で表示できる。

## CPU（`AI`）
`AI.choose(view, 整数の種, opts?)` → 行動。`View` だけを見る。消費しないアイテムの後は、もう一度呼ぶ。
置く・引くは全部、アイテムは1手試した点の上位 `beam` 個を、αβ で `depth` 手番読む。アイテムごとの特別扱いはない。
乱数や引く札で結果が変わるアイテムは `chance` 通りの平均。既定値は `AI.defaults`。
強さと速さは `tools/luau.sh tools/strength.luau -a 対局数 組 種`（組は省略で全部）。
限界: 相手の返しではアイテムを読まない（読むと実測で弱くなった）ので、アイテムへの備えになる札は低く評価されやすい。
自分の次の手番以降のアイテムも読まない（仕込んで後で使う組み合わせは偶然頼み）。

## アイテムを足す
1. `src/shared/itemDefs/` のファイル（分担するなら新しいファイルを作り、`Items.luau` の `files` に1行足す）に定義を書く。
2. 検査を実行し、error を0にする。warn は読んで判断する。

```lua
{
    id = "crossBomb", name = "十字ボム", desc = "選んだマスと上下左右を消す",
    cost = 24, rarity = "superRare",      -- common / uncommon / superRare / legendary
    free = true,                          -- 手番を消費しないときだけ書く
    targets = { { kind = "cell", who = "piece" } },          -- 0〜2個
    -- rel = "distinct",                  -- 対象が2個のときだけ書く、組み合わせ条件
    when = { cond = "piecesLess", n = 2 },-- 使える条件（省略可）
    effects = { { op = "remove", at = "t1.cross" } },        -- 上から順に実行
}
```

**対象** `targets[1]` は効果の中で `"t1"`、`targets[2]` は `"t2"`。
| kind | who（先頭が既定） | 値 |
|---|---|---|
| `cell` | piece mine enemy stone wild colored empty notMine notEnemy。`top=true` で上が空のコマだけ、`unguarded=true` でお守りつきを除く | マス番号 |
| `column` | open（自分が置ける）enemyOpen（上が空き）nonEmpty hasMine hasEnemy any | 1〜5 |
| `row` | nonEmpty any | 1〜5 |
| `side` | any | 1=左 2=右 |
| `hand` / `used` | any free turn / any | アイテム番号 |

`rel`: any（既定）distinct unordered（順番なし・別々）atMost（順番なし・同じも可）adjacentCells neighbors（隣・順番なし）adjacent（隣・順番あり）sameRow sameColumn。

**範囲** `at`
- 対象がマス: `t1` と `t1.` + cross around box diagonal xshape above below sides col row。`both`=t1とt2
- 対象が列: `t1` `t1.bottom` `t1.top`　対象が段: `t1`
- 対象なし: all corners center centerBox edge bottomRow topRow middleCol sideCols diagonals tops row1〜row5 col1〜col5

`random = n` を付けると、範囲から無作為に n 個だけ選ぶ。`mine`/`enemy` ににじは含まれない。

**条件** `when`（アイテムにも、1つの効果にも付けられる。`no = true` で反対）: piecesLess handLess handAtMost boardAtLeast enemyThreat turnAtLeast。

**使えるかどうかは自動で決まる。** 対象がない、何も変わらない、途中の効果が実行できない（満杯の列に置くなど）使い方は、合法手に出ない。勝敗はすべての効果が終わった後に1回だけ判定する。

知っておくこと:
- `who = "enemy"` の制限は相手の次の手番から、`"me"` は自分の次の手番から効く（`now = true` で今から）。
- 時限（`timer`, `turns`）は両者の手番を数える。1=この手番の終わり、2=相手の手番の終わり、3=次の自分の手番の終わり。
- 普通に置く `place`（`noWin` なし）は4目を完成できる。2個以上置く効果には `noWin = true` を付ける。追加の手番は `skip` と `{ op="banWin", who="me" }` を組にする。
- `empower` は `free = true` 専用で、使うと必ず続けて置く。

**上位互換の検査** コストが同じか安く、手番の消費でも負けないアイテムが、次のどちらかなら error。
- behaviour: 集めた場面すべてで、相手のアイテムの結果を全部作れる。
- structure: 対象が同じで、効果の数・範囲が勝る、得なおまけが付く、代償がない。

どちらにも当てはまらない実質的な上位互換（別の種類の効果で、いつも得になるなど）は見つけられない。対戦結果で確かめる。

## 部品を足す
`Effects.luau` に `ops.名前 = { doc, params, gain, build, risky?, sure?, needs?, loops? }` を書く（意味はファイル先頭）。
- `build(p, ctx)` は `run(s, me, t1, t2)` を返す。戻り値は 1=変化 / 0=変化なし / -1=使えない。-1 を返しうるなら `risky` が必要。
- 盤を変えたら最後に `Board.settle(s)`。乱数は `s.rng` を進めて使う。見えない情報の中身で戻り値を変えない（合法手から漏れる）。合法手の試し打ちは乱数を固定する。無作為に選ぶときは変化するマスだけから選ぶ。盤を無作為に変える部品を足したら `ItemSet` の `random` 判定にも足す（4目禁止中は使えなくなる）。
- 状態に項目を足すなら `Engine.new`・`State`・`copyInto` の3か所と、隠すものなら `View.of`、比べるものなら `Validate` の `signature`。項目は今32個で、33個目から複製が遅くなる。
- `tests/effects.spec.luau` にテスト、`tests/fuzz.spec.luau` の一覧に1つ足す（足さないと失敗する）。
