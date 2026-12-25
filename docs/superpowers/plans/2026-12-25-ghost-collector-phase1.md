# おばけ収集 第1段階 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ワールド1で、照らして、吸って、引っ張り合い、捕まえ、図鑑に入り、5匹まで連れ歩けるようにする。

**Architecture:** ルールは Roblox に依存しない純粋な Luau モジュール（`src/shared`）に置き、Lune でテストする。Roblox の機能（DataStore、描画、入力）は薄い層（`src/server`、`src/client`）に閉じ込め、サーバーが全ての判定を持つ。ワールドと仮の見た目はコードで組み立てる。

**Tech Stack:** Luau, Rojo 7.8.1, Lune 0.11.2（どちらも `cargo install`）

**Spec:** `docs/superpowers/specs/2026-12-25-ghost-collector-design.md`

## Global Constraints

- ルール判定はサーバー側。クライアントの申告（位置・捕獲結果）は信用しない。クライアントが送るのは狙いの向き、吸引の開始/終了、操作要求だけ。
- 在庫は全サーバー共有で、正本は DataStore。更新は `UpdateAsync` のみ。二重取得・複製が起きないこと。
- サーバーへの割り当てには期限を付け、返却に失敗しても自動で回収する。
- レア度は ふつう `common` / めずらしい `uncommon` / 超レア `superRare` / 伝説 `legendary`。
- `superRare` と `legendary` は1種類につき1人1匹まで。逃がすと在庫に戻り、図鑑の記録は残る。
- 連れ歩きは5匹まで。仲間は照明や捕獲を手伝わない。
- 掃除機は右手、ライトは左手。操作は掃除機の狙い1つ。掃除機の性能差はない。
- おばけは反撃せず逃げ回る。
- 対応端末: スマホ、PC、ゲーム機。
- モジュール同士は文字列 require（`require("./Name")`）。Roblox と Lune の両方で動くようにする。
- 担当モデル: 基本 haiku。Task 2・8・9 は sonnet。
- コミットは自分が作ったファイルだけをパス指定で行う（並列作業のため `git add -A` は禁止）。

## Review Focus

1. 2つのサーバーが同じ最後の1匹を取り合う → 捕れるのは片方だけ（Task 2 のテスト）。
2. 在庫を減らした直後にプロフィール保存が失敗する → おばけを失わず再保存する（Task 8）。
3. 同じプレイヤーが別サーバーに同時に入っている（素早い移動） → 後から書く古いデータで上書きしない（Task 8）。
4. 吸引中に退出・死亡する → ゲージが消え、おばけは残る（Task 3・9）。
5. 改造クライアントが壁越しや後ろ向きの「吸引」を送る → ゲージが増えない（Task 3・9）。

## 並列の順番

- 波0（直列）: Task 1
- 波1（並列 6）: Task 2, 3, 4, 5, 6, 7
- 波2（並列 4）: Task 8, 9, 10, 11
- 波3（直列）: Task 12

---

### Task 1: 土台・共通型・おばけ一覧

**Files:** Create `default.project.json`, `src/shared/Types.luau`, `src/shared/Config.luau`, `src/shared/Catalog.luau`, `tests/run.luau`, `tests/lib.luau`, `tests/catalog.spec.luau`

**Interfaces (Produces):**
- `Types`: `V3 = {x: number, y: number, z: number}`、`Rarity`（上の4値）、`GhostDef = {id: string, name: string, rarity: Rarity, family: string, quota: number, periodSec: number, perServer: number, availability: "always"|"seasonal"|"event", bright: boolean}`
- `Config`: `FILL_PER_SEC=0.25, DECAY_PER_SEC=0.1, RANGE=40, HALF_ANGLE_DEG=8, MAX_FOLLOWERS=5, FIDGET_RADIUS=30, ALLOC_TTL=600, LIGHT_LAG_SEC=0.15, LIGHT_OFFSET={x=-1.5,y=-1,z=0}`
- `Catalog.list: {GhostDef}`、`Catalog.get(id: string): GhostDef?`
- `tests/lib.luau`: `test(name: string, fn: () -> ())`、`eq(actual, expected)`。`tests/run.luau` は `tests/*.spec.luau` を全部実行し、失敗があれば終了コード1。

Catalog の中身（quota / periodSec / perServer はレア度で決める: common 500/600/6、uncommon 100/3600/3、superRare 10/86400/1、legendary 3/86400/1）:

| id | name | rarity | family |
|---|---|---|---|
| tomoshibi | ともしび | common | light |
| nebosuke | ねぼすけ | common | sleepy |
| honyomi | ほんよみ | uncommon | scholar |
| yukinko | ゆきんこ | uncommon | snow |
| kakurenbo | かくれんぼ | uncommon | shy |
| hotarubi | ほたるび | superRare | light |
| nushi | ぬし（見た目は未作成） | legendary | shy |

- [ ] **Step 1:** `cargo install lune --version 0.11.2 --locked` と `cargo install rojo --version 7.8.1 --locked`。Expected: `lune --version` と `rojo --version` が版を表示。失敗したら止めて報告。
- [ ] **Step 2: テストを書く**（`tests/catalog.spec.luau`）

```lua
test("catalog has 7 unique ids and every rarity", function()
    local seen, rar = {}, {}
    for _, g in Catalog.list do
        eq(seen[g.id], nil); seen[g.id] = true; rar[g.rarity] = true
    end
    eq(#Catalog.list, 7)
    eq(rar.common and rar.uncommon and rar.superRare and rar.legendary, true)
end)
test("unknown id is nil", function() eq(Catalog.get("x"), nil) end)
```

- [ ] **Step 3:** `lune run tests/run` → FAIL（module が無い）
- [ ] **Step 4:** 実装。`default.project.json` は `src/shared`→`ReplicatedStorage.Shared`、`src/server`→`ServerScriptService.Server`、`src/client`→`StarterPlayer.StarterPlayerScripts.Client`。
- [ ] **Step 5:** `lune run tests/run` → PASS、`rojo build -o build/game.rbxl` → 成功。`build/` を `.gitignore` に追加してコミット。

### Task 2: 全サーバー共有の在庫ルール（sonnet）

**Files:** Create `src/shared/Stock.luau`, `tests/stock.spec.luau`

**Interfaces (Produces):** 状態 `StockState = {available: number, lastRefill: number, alloc: {[string]: {count: number, expiresAt: number}}}`。全て入力を書き換えず新しい状態を返す。
- `Stock.new(def: GhostDef, now: number): StockState`（available = quota）
- `Stock.sync(state, def, now): StockState`（期限切れ割り当てを available に戻す → 期間が過ぎていれば `available = max(available, quota - 割り当て合計)`。`availability ~= "always"` は `def.quota == 0` のとき補充なし）
- `Stock.allocate(state, def, serverId: string, now): (StockState, number)`（そのサーバーの保持が `perServer` になるまで移し、期限を `now + ALLOC_TTL` に延長。戻り値は保持数）
- `Stock.capture(state, def, serverId, now): (StockState, boolean)`（自分の割り当てを1減らす。無ければ false）
- `Stock.release(state, def): StockState`（available +1）
- `Stock.returnServer(state, serverId): StockState`

- [ ] **Step 1: テストを書く**（`def` は quota=1, periodSec=100, perServer=1）

```lua
test("last one goes to only one server", function()
    local s = Stock.new(def, 0)
    local s1, a = Stock.allocate(s, def, "A", 0)
    local s2, b = Stock.allocate(s1, def, "B", 0)
    eq(a, 1); eq(b, 0)
    local _, ok = Stock.capture(s2, def, "B", 1); eq(ok, false)
    local s3, ok2 = Stock.capture(s2, def, "A", 1); eq(ok2, true)
    local _, ok3 = Stock.capture(s3, def, "A", 1); eq(ok3, false)
end)
test("expired allocation is reclaimed", function()
    local s = Stock.allocate(Stock.new(def, 0), def, "A", 0)
    local _, ok = Stock.capture(s, def, "A", 601); eq(ok, false)
    local _, b = Stock.allocate(s, def, "B", 601); eq(b, 1)
end)
test("refill after period, never above quota", function()
    local s = Stock.allocate(Stock.new(def, 0), def, "A", 0)
    s = Stock.capture(s, def, "A", 1)
    eq(Stock.sync(s, def, 99).available, 0)
    eq(Stock.sync(s, def, 100).available, 1)
    eq(Stock.sync(Stock.sync(s, def, 100), def, 200).available, 1)
end)
test("release returns to stock even above quota", function()
    eq(Stock.release(Stock.new(def, 0), def).available, 2)
end)
```

- [ ] **Step 2:** FAIL を確認 → 実装 → PASS → コミット

### Task 3: 狙い判定と引っ張り合い

**Files:** Create `src/shared/Aim.luau`, `src/shared/Tug.luau`, `tests/tug.spec.luau`

**Interfaces (Produces):**
- `Aim.isOnTarget(origin: V3, dir: V3, target: V3, range: number, halfAngleDeg: number): boolean`（dir の長さは問わない。長さ0や NaN は false）
- `Tug.new(): TugState`、`Tug.step(state, dt: number, aiming: {[number]: boolean}): (TugState, number?)`（キーは userId。aiming に無い人は吸引をやめた扱いで削除、false は狙い外れで減少。2番目の戻り値は勝者。同じ step で複数が1に達したら超過量が大きい方、同量なら userId が小さい方）
- `Tug.progress(state, userId): number`

- [ ] **Step 1: テストを書く**

```lua
local O, F = {x=0,y=0,z=0}, {x=0,y=0,z=-1}
test("aim front only", function()
    eq(Aim.isOnTarget(O, F, {x=0,y=0,z=-10}, 40, 8), true)
    eq(Aim.isOnTarget(O, F, {x=0,y=0,z=10}, 40, 8), false)
    eq(Aim.isOnTarget(O, F, {x=0,y=0,z=-41}, 40, 8), false)
    eq(Aim.isOnTarget(O, {x=0,y=0,z=0}, {x=0,y=0,z=-10}, 40, 8), false)
end)
test("fills in 4s, decays when off, removed when gone", function()
    local s, w = Tug.step(Tug.new(), 2, {[1]=true}); eq(w, nil); eq(Tug.progress(s,1), 0.5)
    s = Tug.step(s, 1, {[1]=false}); eq(Tug.progress(s,1), 0.4)
    eq(Tug.progress(Tug.step(s, 0.1, {}), 1), 0)
    local _, win = Tug.step(s, 2.4, {[1]=true}); eq(win, 1)
end)
test("first to fill wins", function()
    local s = Tug.step(Tug.new(), 1, {[2]=true})
    local _, w = Tug.step(s, 3, {[1]=true,[2]=true}); eq(w, 2)
end)
```

（浮動小数の比較は `eq` で誤差 1e-9 を許す。）

- [ ] **Step 2:** FAIL → 実装 → PASS → コミット

### Task 4: プロフィール（所持・上限・図鑑・仲間）

**Files:** Create `src/shared/Profile.luau`, `tests/profile.spec.luau`

**Interfaces (Produces):** `ProfileData = {version: number, nextUid: number, owned: {[string]: string}, dex: {[string]: boolean}, followers: {string}}`（`owned[uid] = ghostId`、uid は文字列）
- `Profile.new(): ProfileData`
- `Profile.canCapture(p, def): boolean`
- `Profile.add(p, def): (ProfileData, string?)`（uid を返す。上限なら nil。仲間が5未満なら自動で加える）
- `Profile.release(p, uid): (ProfileData, string?)`（逃がした ghostId。無ければ nil。仲間からも外す）
- `Profile.setFollowers(p, uids: {string}): (ProfileData, boolean)`（6件以上、重複、未所持は false で変更なし）

- [ ] **Step 1: テストを書く**（`rare` は superRare、`com` は common の def）

```lua
test("rare capped at one, common not", function()
    local p = Profile.add(Profile.new(), rare)
    eq(Profile.canCapture(p, rare), false); eq(select(2, Profile.add(p, rare)), nil)
    eq(Profile.canCapture(Profile.add(p, com), com), true)
end)
test("release keeps dex, removes follower", function()
    local p, uid = Profile.add(Profile.new(), com)
    local q, id = Profile.release(p, uid)
    eq(id, com.id); eq(q.dex[com.id], true); eq(#q.followers, 0); eq(q.owned[uid], nil)
    eq(select(2, Profile.release(q, uid)), nil)
end)
test("followers max 5", function()
    local p, ids = Profile.new(), {}
    for i = 1, 6 do p, ids[i] = Profile.add(p, com) end
    eq(#p.followers, 5); eq(select(2, Profile.setFollowers(p, ids)), false)
    eq(select(2, Profile.setFollowers(p, {ids[1], ids[1]})), false)
end)
```

- [ ] **Step 2:** FAIL → 実装 → PASS → コミット

### Task 5: 逃げる動きと、仲間のそわそわ

**Files:** Create `src/shared/Flee.luau`, `src/shared/Follow.luau`, `tests/motion.spec.luau`

**Interfaces (Produces):**
- `Flee.step(pos: V3, threats: {V3}, min: V3, max: V3, speed: number, dt: number, t: number): V3`（threats が無ければ小さく漂う。あれば遠ざかる。常に min/max の箱の中。y も含む）
- `Follow.slot(index: number, ownerPos: V3, ownerLook: V3): V3`（index 1..5、持ち主の後ろに扇形、高さ +2）
- `Follow.isFidgeting(followerFamily: string, followerPos: V3, wild: {{family: string, pos: V3}}, radius: number): boolean`

- [ ] **Step 1: テストを書く**: 脅威から距離が増える / 箱の角で脅威があっても箱から出ない / 同じ family が半径29で true、31で false、違う family は false / 5つの slot が互いに2以上離れ、全て持ち主の後ろ（`dot(slot - owner, look) < 0`）。
- [ ] **Step 2:** FAIL → 実装 → PASS → コミット

### Task 6: 左手ライトの向き

**Files:** Create `src/shared/Flashlight.luau`, `tests/flashlight.spec.luau`

**Interfaces (Produces):** `Flashlight.step(current: V3, aim: V3, dt: number): V3`（単位ベクトル。`LIGHT_LAG_SEC` の指数で追従）、`Flashlight.origin(camPos: V3, camRight: V3, camUp: V3): V3`（`LIGHT_OFFSET` を適用）

- [ ] **Step 1: テストを書く**: aim を90度変えた直後（dt=0.016）は現在の向きに近い / dt=1 後は aim との内積 > 0.99 / dt=0 で変わらない / origin はカメラの左下（x=-1.5, y=-1）/ 正反対の向きでも NaN にならない。
- [ ] **Step 2:** FAIL → 実装 → PASS → コミット

### Task 7: ワールド1と仮のおばけの見た目

**Files:** Create `src/shared/WorldLayout.luau`, `src/server/WorldBuilder.luau`, `src/shared/GhostVisual.luau`, `tests/world.spec.luau`

**Interfaces (Produces):**
- `WorldLayout.rooms: {{id: string, min: V3, max: V3, floor: number, bright: boolean, spawns: {string}}}`（夜の洋館と庭。地下・1階・2階・屋根裏の4階層、12部屋以上、庭は明るい場所を含む。`spawns` は Catalog の id）
- `WorldBuilder.build(parent: Instance): ()`（床・壁・出入口・階段・照明を Part で作る。全部屋が歩いて行ける）
- `GhostVisual.create(ghostId: string): Model`（`ReplicatedStorage.GhostModels/<id>` があれば複製、無ければ色付きの仮の形。`PrimaryPart` を持つ）

- [ ] **Step 1: テストを書く**: 部屋12以上 / floor が4種類 / 部屋の箱が重ならない / 全 ghost id がどこかの部屋に出る / 全 spawn id が Catalog にある / bright と暗い部屋の両方がある。
- [ ] **Step 2:** FAIL → 実装 → PASS → `rojo build` 成功 → コミット

### Task 8: 保存（在庫とプロフィールの DataStore 層）（sonnet）

**Files:** Create `src/shared/Persistence.luau`, `src/server/Stores.luau`, `tests/persistence.spec.luau`

**Interfaces:**
- Consumes: `Stock`, `Profile`
- Produces: `Persistence.new(store: {UpdateAsync: (any, string, (any) -> any) -> any}, serverId: string, clock: () -> number)` と
  - `:allocate(def): number`、`:capture(def): boolean`、`:release(def): boolean`、`:returnAll(): ()`
  - `:load(userId): ProfileData?`（他サーバーの有効なロックがあれば nil。ロックは60秒）
  - `:save(userId, p): boolean`（自分のロックでなければ false）、`:unlock(userId): ()`
  - `:commitCapture(userId, p, def): (ProfileData, "ok"|"noStock"|"capped"|"pendingSave")`
- `Stores.real(): Persistence`（DataStoreService、`game.JobId`）

- [ ] **Step 1: テストを書く**（偽の store はメモリ表。`failNext` で次の `UpdateAsync` を失敗させられる）

```lua
test("save failure after stock decrement keeps the ghost", function()
    local db = fakeStore(); local p = Persistence.new(db, "A", clock)
    local prof = p:load(1); p:allocate(def)
    db.failKey = "profile:1"
    local q, r = p:commitCapture(1, prof, def)
    eq(r, "pendingSave"); eq(countOwned(q), 1)
    db.failKey = nil; eq(p:save(1, q), true)
end)
test("second server cannot load or overwrite", function()
    local db = fakeStore()
    local a = Persistence.new(db, "A", clock); local b = Persistence.new(db, "B", clock)
    local prof = a:load(1); eq(b:load(1), nil); eq(b:save(1, prof), false)
    now += 61; eq(b:load(1) ~= nil, true); eq(a:save(1, prof), false)
end)
test("no stock, no ghost", function()
    local a = Persistence.new(fakeStore(), "A", clock)
    local prof = a:load(1)
    local q, r = a:commitCapture(1, prof, def); eq(r, "noStock"); eq(countOwned(q), 0)
end)
```

- [ ] **Step 2:** FAIL → 実装（在庫キー `stock:<id>`、失敗は pcall で受けて false/0）→ PASS → コミット

### Task 9: サーバーの出現と捕獲（sonnet）

**Files:** Create `src/shared/Remotes.luau`, `src/shared/CaptureSession.luau`, `src/server/GhostService.luau`, `src/server/Main.server.luau`, `tests/capture.spec.luau`

**Interfaces:**
- Consumes: Task 1〜8 の全て
- Produces: `Remotes` の名前: `Suck(active: boolean, dir: Vector3)`、`Release(uid)`、`SetFollowers(uids)`、`Emote(name)`（client→server）、`State(profile)`、`Gauge(ghostUid, progress)`、`Notice(text)`（server→client）。出現したおばけは `workspace.Ghosts/<uid>` の Model、属性 `GhostId`
- `CaptureSession.aiming(ghostPos, players: {{userId, origin: V3, dir: V3, sucking: boolean, visible: boolean, canCapture: boolean, alive: boolean}}): {[number]: boolean}`（`Tug.step` に渡す表。吸っていない・死亡・上限の人は入れない。射線が通らない（visible=false）と角度外は false）

- [ ] **Step 1: テストを書く**: 後ろ向き→false / visible=false→false / alive=false・sucking=false・canCapture=false→キー無し / 正面→true。
- [ ] **Step 2:** FAIL → `CaptureSession` 実装 → PASS
- [ ] **Step 3:** `GhostService`（起動時と60秒ごとに `allocate`、部屋に出現、`Heartbeat` で Flee と Tug、origin はサーバー側の頭の位置、射線は Raycast、勝者は `commitCapture`、`noStock` なら消して通知、サーバー終了時 `returnAll`）と `Main.server`（World 作成、読込/保存、退出時 unlock、Remote の型と頻度の検査）を実装。`pendingSave` は10秒ごとに再保存。
- [ ] **Step 4:** `lune run tests/run` と `rojo build` が成功 → コミット

### Task 10: クライアントの掃除機とライト

**Files:** Create `src/client/Vacuum.client.luau`, `src/client/Visibility.client.luau`

**Interfaces:** Consumes: `Remotes`, `Flashlight`, `WorldLayout`, `workspace.Ghosts`

- [ ] **Step 1:** 掃除機: PC は左クリック長押し、スマホは画面右下の長押しボタン、ゲーム機は R2。押している間 0.1 秒ごとに `Suck(true, camera.LookVector)`、離すと `Suck(false, …)`。画面中央に照準とゲージ。
- [ ] **Step 2:** ライト: 左手側の `Flashlight.origin` に SpotLight を置き、`Flashlight.step` の向きに向ける。暗い部屋のおばけは光の円すい内だけ表示、明るい部屋では常に表示（見た目だけで、判定には使わない）。
- [ ] **Step 3:** `rojo build` 成功 → コミット

### Task 11: 図鑑・保管・仲間の画面とエモート

**Files:** Create `src/client/Dex.client.luau`, `src/client/Followers.client.luau`

**Interfaces:** Consumes: `Remotes`, `Catalog`, `Follow`, `GhostVisual`, `Config`

- [ ] **Step 1:** 図鑑（未発見は「？」）と保管一覧。仲間の入れ替え（5匹まで）と「逃がす」（確認つき）。
- [ ] **Step 2:** 仲間を `Follow.slot` に追従表示。`Follow.isFidgeting` が真なら小刻みに揺らす。自分のエモート再生を検知して仲間も跳ねる。「おばけにエモート」ボタン（跳ねる・回る）。他プレイヤーの仲間も表示（サーバーが `followerIds` 属性を Player に付ける）。
- [ ] **Step 3:** `rojo build` 成功 → コミット

`Main.server`（Task 9）は Player 属性 `FollowerIds`（ghostId のカンマ区切り）を更新し、`Emote` を全員に中継する。Task 11 はこの属性名を読む。

### Task 12: Roblox 上の確認と公開

**Files:** Create `tools/publish.sh`, `docs/notes/phase1-check.md`

**前提:** Open Cloud の API キー（ユーザーが「後で」と保留中）と、空のゲームの universeId / placeId。無い間は Step 3 以降を実行せず、ユーザーに伝える。

- [ ] **Step 1:** `lune run tests/run` 全部 PASS、`rojo build -o build/game.rbxl` 成功。
- [ ] **Step 2:** `docs/notes/phase1-check.md` に手動確認項目: 全部屋を歩ける / 暗室で光の中だけ見える / 2人で引っ張り合い / 抜けて入り直しても所持が残る / スマホで吸える / Review Focus の5件。
- [ ] **Step 3:** `tools/publish.sh`（環境変数 `UNIVERSE_ID` `PLACE_ID`、`build/game.rbxl` を Open Cloud の place publishing に送る。キーはネットワークシークレットが付けるので書かない）。公式の現行リファレンスでパスを確認してから書く。
- [ ] **Step 4:** 公開して、ユーザーのスマホ/Windows で Step 2 を確認してもらう。
