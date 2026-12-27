--!native
--!optimize 2
-- 対局の進行。状態は平らなテーブル1つで、clone は table.clone だけ（中の配列は書き換えず、差し替える）。
-- 行動はただの数: 1〜5=その列に置く 6=引く 7=何もしない それ以上=アイテム番号*65536 + t1*256 + t2
local Board = require("./Board")
local Config = require("./Config")
local Effects = require("./Effects")
local ItemSet = require("./ItemSet")
local Moves = require("./Moves")
local Rng = require("./Rng")

local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, btest = bit32.lshift, bit32.rshift, bit32.btest
local hasLine, countThrees = Board.hasLine, Board.countThrees
local openCols, winningCols, drop = Moves.openCols, Moves.winningCols, Moves.drop
local exec = ItemSet.exec
local MAX_TURNS, FREE_TURNS = Config.maxTurns, Config.itemFreeTurns

local Engine = {}

Engine.DRAW, Engine.PASS = 6, 7
-- s.over の値
Engine.PLAYING, Engine.TIE = 0, 3

export type State = {
	set: any, -- ItemSet
	-- 盤の層（Board を参照）
	a: number, b: number, stone: number, guard: number, fix: number,
	t0: number, t1: number, boom: number,
	p: number, -- 今の手番のプレイヤー（1/2）
	turn: number, -- 何手番目か（1から。休みは数えない）
	free: number, -- この手番で消費しないアイテムを使ったら1
	buff: number, -- この手番に置くコマの特別な印
	over: number, -- 0=対局中 1/2=勝者 3=引き分け
	why: string, -- "" / line / tiebreak / limit
	st1: number, st2: number, tr1: number, tr2: number, w1: number, w2: number, -- 制限・わな・無効化
	hand1: { number }, hand2: { number },
	deck1: { number }, deck2: { number }, dn1: number, dn2: number, -- 山は deck[1..dn]。次に引くのは deck[dn]
	used1: { number }, used2: { number }, -- 使った・捨てたカード（公開）
	rev1: { number }, rev2: { number }, -- hand1/hand2 のうち、相手に知られているカード
	rng: number,
}

-- deck1, deck2 はアイテムidの配列。seed は整数。first を省くと先手は種で決まる。
function Engine.new(set: any, deck1: { string }, deck2: { string }, seed: number, first: number?): State
	local rng = Rng.seed(seed)
	local decks = {}
	for i, ids in { deck1, deck2 } do
		local list = table.create(#ids)
		for j, id in ids do
			list[j] = set.byId[id] or error(`unknown item "{id}"`, 2)
		end
		rng = Rng.shuffle(list, rng)
		decks[i] = list
	end
	rng = Rng.next(rng)
	local s: any = {
		set = set,
		a = 0, b = 0, stone = 0, guard = 0, fix = 0, t0 = 0, t1 = 0, boom = 0,
		p = first or rshift(rng, 8) % 2 + 1,
		turn = 1, free = 0, buff = 0, over = 0, why = "",
		st1 = 0, st2 = 0, tr1 = 0, tr2 = 0, w1 = 0, w2 = 0,
		hand1 = {}, hand2 = {}, deck1 = decks[1], deck2 = decks[2],
		dn1 = #decks[1], dn2 = #decks[2],
		used1 = {}, used2 = {}, rev1 = {}, rev2 = {},
		rng = rng,
	}
	Effects.drawCards(s, 1, Config.startHand)
	Effects.drawCards(s, 2, Config.startHand)
	return s
end

function Engine.clone(s: State): State
	return table.clone(s)
end

-- 既にある状態 to を from と同じにする。clone と違いメモリを確保しないので、先読みの使い回しに。
-- State に項目を足したら、ここにも足すこと（テストが確かめる）。
local function copyInto(to: State, from: State)
	to.set, to.a, to.b, to.stone = from.set, from.a, from.b, from.stone
	to.guard, to.fix, to.t0, to.t1 = from.guard, from.fix, from.t0, from.t1
	to.boom, to.p, to.turn, to.free = from.boom, from.p, from.turn, from.free
	to.buff, to.over, to.why, to.st1 = from.buff, from.over, from.why, from.st1
	to.st2, to.tr1, to.tr2, to.w1 = from.st2, from.tr1, from.tr2, from.w1
	to.w2, to.hand1, to.hand2, to.deck1 = from.w2, from.hand1, from.hand2, from.deck1
	to.deck2, to.dn1, to.dn2, to.used1 = from.deck2, from.dn1, from.dn2, from.used1
	to.used2, to.rev1, to.rev2, to.rng = from.used2, from.rev1, from.rev2, from.rng
end
Engine.copyInto = copyInto

function Engine.useAction(itemIndex: number, t1: number?, t2: number?): number
	return itemIndex * 65536 + (t1 or 0) * 256 + (t2 or 0)
end

-- 行動の数を (種類, 値, t1, t2) に分ける。種類: place(値=列) draw pass use(値=アイテム番号)
function Engine.decode(action: number): (string, number, number, number)
	if action >= 65536 then
		return "use", action // 65536, action // 256 % 256, action % 256
	elseif action <= 5 then
		return "place", action, 0, 0
	end
	return if action == 6 then "draw" else "pass", 0, 0, 0
end

----------------------------------------------------------------
-- 勝敗

-- 4目を調べる。終わったら true。
local function checkLines(s: State): boolean
	local one, two = hasLine(s.a), hasLine(s.b)
	if one or two then
		s.over = if one and two then 3 elseif one then 1 else 2
		s.why = "line"
		return true
	end
	return false
end

local function tiebreak(s: State, why: string)
	local one, two = countThrees(s.a), countThrees(s.b)
	s.over = if one > two then 1 elseif two > one then 2 else 3
	s.why = why
end

local function checkOver(s: State): boolean
	if checkLines(s) then
		return true
	end
	-- 全部の列の一番上が埋まったら終わり
	if band(bor(s.a, s.b, s.stone), Board.TOP) == Board.TOP then
		tiebreak(s, "tiebreak")
		return true
	end
	return false
end

-- 時限つきのコマを1手番進める。
local function tick(s: State)
	local t0, t1 = s.t0, s.t1
	local done = band(t0, bnot(t1))
	s.t0, s.t1 = band(t1, bnot(t0)), band(t1, t0)
	if done ~= 0 then
		local area, blast = done, band(done, s.boom)
		if blast ~= 0 then
			local around = bor(lshift(blast, 1), rshift(blast, 1), lshift(blast, 6), rshift(blast, 6))
			area = bor(area, band(around, Board.FIELD, bnot(s.guard)))
		end
		Board.clear(s, area)
		Board.settle(s)
	end
end

local function endTurn(s: State)
	s.free, s.buff = 0, 0
	local p = s.p
	while true do
		if p == 1 then
			s.st1 = rshift(s.st1, 10)
		else
			s.st2 = rshift(s.st2, 10)
		end
		if bor(s.t0, s.t1) ~= 0 then
			tick(s)
			if checkOver(s) then
				return
			end
		end
		p = 3 - p
		s.p = p
		if not btest(if p == 1 then s.st1 else s.st2, 256) then
			break
		end
		-- 休み。時限と制限だけ進めて、すぐ次の人へ
	end
	s.turn += 1
	if s.turn > MAX_TURNS then
		tiebreak(s, "limit")
	end
end

----------------------------------------------------------------
-- 実行

-- 行動をその場で適用する。legal が返した行動だけを渡すこと（検査しない）。
function Engine.apply(s: State, action: number)
	local p = s.p
	local isFree = false
	if action <= 5 then
		local buff = s.buff
		if buff == 0 then
			drop(s, p, action, 1, 0, 0)
		else
			drop(s, p, action, if btest(buff, 32) then 4 else 1, band(buff, 31), if btest(buff, 16) then 2 else 0)
		end
	elseif action == 6 then
		Effects.drawCards(s, p, 1)
	elseif action >= 65536 then
		local index = action // 65536
		local item = s.set.items[index]
		isFree = item.free
		Effects.takeAt(s, p, table.find(if p == 1 then s.hand1 else s.hand2, index) :: number)
		local ward = if p == 1 then "w2" else "w1"
		if (s :: any)[ward] ~= 0 then
			(s :: any)[ward] = 0 -- 相手の備えで無効。カードと手番はなくなる
		else
			exec(item, s, p, action // 256 % 256, action % 256)
		end
		Effects.push(s, if p == 1 then "used1" else "used2", index)
	end
	if checkOver(s) then
		return
	end
	if isFree then
		s.free = 1
	else
		endTurn(s)
	end
end

-- 複製してから適用する。
function Engine.next(s: State, action: number): State
	local n = table.clone(s)
	Engine.apply(n, action)
	return n
end

----------------------------------------------------------------
-- 合法手

local scratch: any = nil -- 試し打ち用に使い回す状態

-- 今使えるアイテムの、対象まで決めた行動を out の n+1 番目から足して、個数を返す。
local function itemActions(s: State, item: any, noWin: boolean, out: { number }, n: number): number
	local p = s.p
	-- 4目禁止中は、盤が無作為に変わるアイテムは使えない（目しだいで禁止を破るため）
	if (noWin and item.random) or (item.when and not item.when(s, p)) then
		return n
	end
	local base, trial = item.index * 65536, item.trial or noWin
	local before: any
	if trial then
		-- 実際に使うときと同じく、このカード自身を手札から抜いた状態で試す
		before = table.clone(s)
		scratch = scratch or table.clone(s)
		Effects.takeAt(before, p, table.find(if p == 1 then s.hand1 else s.hand2, item.index) :: number)
	end
	ItemSet.eachTarget(s, p, item, function(t1, t2)
		if trial then
			local probe = scratch
			copyInto(probe, before)
			probe.rng = 1 -- 合法かどうかは、隠れた乱数に左右されない
			if exec(item, probe, p, t1, t2) ~= 1 then
				return
			end
			if noWin and hasLine(if p == 1 then probe.a else probe.b) then
				return
			end
		end
		n += 1
		out[n] = base + t1 * 256 + t2
	end)
	return n
end

-- 今の手番の合法な行動の配列。対局中なら必ず1つ以上ある。
-- 並び: 置く（なければ何もしない）→ 引く → アイテム（手札順）
-- noItems=true ならアイテムを数えない（深い読みを速くするため）。
function Engine.legal(s: State, noItems: boolean?): { number }
	local out: { number } = {}
	if s.over ~= 0 then
		return out
	end
	local p, n = s.p, 0
	local flags = if p == 1 then s.st1 else s.st2
	local noWin = btest(flags, 128)
	local cols = openCols(s, p)
	if noWin then
		cols = band(cols, bnot(winningCols(s, p, cols)))
	end
	for c = 1, 5 do
		if btest(cols, lshift(1, c - 1)) then
			n += 1
			out[n] = c
		end
	end
	if n == 0 then
		out[1] = 7
		n = 1
	end
	if s.buff ~= 0 then
		return out -- コマを強くした後は、必ず置く
	end
	if (if p == 1 then s.dn1 else s.dn2) > 0 and not btest(flags, 64) then
		n += 1
		out[n] = 6
	end
	if not noItems and s.turn > FREE_TURNS and not btest(flags, 32) then
		local hand, items = if p == 1 then s.hand1 else s.hand2, s.set.items
		for i, card in hand do
			local item = items[card]
			if (s.free == 0 or not item.free) and table.find(hand, card) == i then
				n = itemActions(s, item, noWin, out, n)
			end
		end
	end
	return out
end

-- サーバーが受け取った行動の検査用。
function Engine.isLegal(s: State, action: number): boolean
	return table.find(Engine.legal(s), action) ~= nil
end

-- プレイヤー p が、普通に1個置くだけで4目になる列（ビット0=列1）。AIの読みを速くするため。
function Engine.winningCols(s: State, p: number): number
	return winningCols(s, p, openCols(s, p))
end

return Engine
