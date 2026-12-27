--!native
--!optimize 2
-- 盤。すべて30ビット以内の数（ビット盤）で持つ。
-- マス番号 = (列-1)*6 + (段-1)。列は左から1〜5、段は下から1〜5。各列の6ビット目は番兵で常に0。
-- 層: a=プレイヤー1のコマ b=プレイヤー2のコマ（両方立つ=にじ、どちらの色にもなる）stone=石
--     guard=お守り fix=落ちない t0,t1=残り手番(2ビット) boom=時間切れで爆発
local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, countrz = bit32.lshift, bit32.rshift, bit32.countrz

local Board = {}

Board.LAYERS = table.freeze({ "a", "b", "stone", "guard", "fix", "t0", "t1", "boom" })

function Board.cell(col: number, row: number): number
	return (col - 1) * 6 + row - 1
end

local COL, ROW = {}, {}
for i = 1, 5 do
	COL[i] = lshift(31, (i - 1) * 6)
	local m = 0
	for c = 1, 5 do
		m = bor(m, lshift(1, Board.cell(c, i)))
	end
	ROW[i] = m
end
local FIELD = bor(COL[1], COL[2], COL[3], COL[4], COL[5])
local TOP = ROW[5]
Board.COL, Board.ROW, Board.FIELD, Board.TOP = COL, ROW, FIELD, TOP

-- 列の5ビットの埋まり方+1 → 次に落ちたコマが止まる段-1（満杯なら-1）
local LAND = {}
for occ = 0, 31 do
	local r = 5
	while r > 0 and band(occ, lshift(1, r - 1)) == 0 do
		r -= 1
	end
	LAND[occ + 1] = if r == 5 then -1 else r
end

-- 列に落としたコマが止まるビット。満杯なら0。
function Board.landing(occ: number, col: number): number
	local sh = (col - 1) * 6
	local r = LAND[band(rshift(occ, sh), 31) + 1]
	return if r < 0 then 0 else lshift(1, sh + r)
end

function Board.hasLine(m: number): boolean
	local x = band(m, rshift(m, 1))
	if band(x, rshift(x, 2)) ~= 0 then
		return true
	end
	x = band(m, rshift(m, 6))
	if band(x, rshift(x, 12)) ~= 0 then
		return true
	end
	x = band(m, rshift(m, 5))
	if band(x, rshift(x, 10)) ~= 0 then
		return true
	end
	x = band(m, rshift(m, 7))
	return band(x, rshift(x, 14)) ~= 0
end

-- m に1個足すと4目になるマス（埋まっているかは見ない）。相手のリーチの地図にもなる。
function Board.winCells(m: number): number
	-- 縦(1)、横(6)、斜め(5, 7)。それぞれ xxx_ xx_x x_xx _xxx
	local l, r = lshift(m, 1), rshift(m, 1)
	local out = bor(band(l, lshift(m, 2), bor(lshift(m, 3), r)), band(r, rshift(m, 2), bor(l, rshift(m, 3))))
	l, r = lshift(m, 6), rshift(m, 6)
	out = bor(out, band(l, lshift(m, 12), bor(lshift(m, 18), r)), band(r, rshift(m, 12), bor(l, rshift(m, 18))))
	l, r = lshift(m, 5), rshift(m, 5)
	out = bor(out, band(l, lshift(m, 10), bor(lshift(m, 15), r)), band(r, rshift(m, 10), bor(l, rshift(m, 15))))
	l, r = lshift(m, 7), rshift(m, 7)
	out = bor(out, band(l, lshift(m, 14), bor(lshift(m, 21), r)), band(r, rshift(m, 14), bor(l, rshift(m, 21))))
	return band(out, FIELD)
end

function Board.popcount(m: number): number
	local n = 0
	while m ~= 0 do
		m = band(m, m - 1)
		n += 1
	end
	return n
end

-- ちょうど3つ連続した並びの数（4つ以上の並びは数えない）。
function Board.countThrees(m: number): number
	local n = 0
	for _, d in { 1, 5, 6, 7 } do
		local x = band(m, rshift(m, d), rshift(m, d * 2))
		n += Board.popcount(band(x, bnot(lshift(m, d)), bnot(rshift(m, d * 3))))
	end
	return n
end

-- 浮いたコマを落とす。fix のコマは動かず、その上に積もる。
function Board.settle(s: any)
	local occ = bor(s.a, s.b, s.stone)
	local loose = band(occ, bnot(s.fix))
	local move = band(loose, lshift(band(bnot(occ), FIELD), 1), FIELD)
	if move == 0 then
		return
	end
	local a, b, stone, guard, fix = s.a, s.b, s.stone, s.guard, s.fix
	local t0, t1, boom = s.t0, s.t1, s.boom
	repeat
		-- すぐ上に続くコマも一緒に1段下げる
		for _ = 1, 3 do
			move = bor(move, band(lshift(move, 1), loose))
		end
		local keep = bnot(move)
		a = bor(band(a, keep), rshift(band(a, move), 1))
		b = bor(band(b, keep), rshift(band(b, move), 1))
		stone = bor(band(stone, keep), rshift(band(stone, move), 1))
		guard = bor(band(guard, keep), rshift(band(guard, move), 1))
		t0 = bor(band(t0, keep), rshift(band(t0, move), 1))
		t1 = bor(band(t1, keep), rshift(band(t1, move), 1))
		boom = bor(band(boom, keep), rshift(band(boom, move), 1))
		occ = bor(a, b, stone)
		loose = band(occ, bnot(fix))
		move = band(loose, lshift(band(bnot(occ), FIELD), 1), FIELD)
	until move == 0
	s.a, s.b, s.stone, s.guard = a, b, stone, guard
	s.t0, s.t1, s.boom = t0, t1, boom
end

-- mask のマスを空にする（落とさない）。
function Board.clear(s: any, mask: number)
	local keep = bnot(mask)
	s.a, s.b, s.stone = band(s.a, keep), band(s.b, keep), band(s.stone, keep)
	s.guard, s.fix = band(s.guard, keep), band(s.fix, keep)
	s.t0, s.t1, s.boom = band(s.t0, keep), band(s.t1, keep), band(s.boom, keep)
end

local function moved(m: number, perm: { number }): number
	local out = 0
	while m ~= 0 do
		local to = perm[countrz(m) + 1]
		if to >= 0 then
			out = bor(out, lshift(1, to))
		end
		m = band(m, m - 1)
	end
	return out
end

-- 並べ替え。perm[マス番号+1] = 移動先のマス番号（-1なら盤から落ちて消える）。
-- 最後に落とし、盤が変わったかどうかを返す。
function Board.permute(s: any, perm: { number }): boolean
	local a, b, stone, guard, fix = s.a, s.b, s.stone, s.guard, s.fix
	local t0, t1, boom = s.t0, s.t1, s.boom
	s.a, s.b, s.stone = moved(a, perm), moved(b, perm), moved(stone, perm)
	if bor(guard, fix, t0, t1) ~= 0 then
		s.guard, s.fix = moved(guard, perm), moved(fix, perm)
		s.t0, s.t1, s.boom = moved(t0, perm), moved(t1, perm), moved(boom, perm)
	end
	Board.settle(s)
	return s.a ~= a
		or s.b ~= b
		or s.stone ~= stone
		or s.guard ~= guard
		or s.fix ~= fix
		or s.t0 ~= t0
		or s.t1 ~= t1
		or s.boom ~= boom
end

-- fn(列, 段) -> 新しい列, 段（nilなら消える）から並べ替え表を作る。
function Board.makePerm(fn: (number, number) -> (number?, number?)): { number }
	local perm = {}
	for i = 1, 30 do
		perm[i] = i - 1
	end
	for c = 1, 5 do
		for r = 1, 5 do
			local c2, r2 = fn(c, r)
			perm[Board.cell(c, r) + 1] = if c2 and r2 then Board.cell(c2, r2) else -1
		end
	end
	return perm
end

-- マスごとの近所の形。NEAR.cross[マス番号+1] など。どれも盤の外は含まない。
local NEAR = {}
local SHAPES = {
	cross = { { 0, 0 }, { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } },
	around = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } },
	box = { { 0, 0 }, { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } },
	diagonal = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } },
	xshape = { { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } },
	above = { { 0, 1 } },
	below = { { 0, -1 } },
	sides = { { 1, 0 }, { -1, 0 } },
	self = { { 0, 0 } },
	col = { { 0, -4 }, { 0, -3 }, { 0, -2 }, { 0, -1 }, { 0, 0 }, { 0, 1 }, { 0, 2 }, { 0, 3 }, { 0, 4 } },
	row = { { -4, 0 }, { -3, 0 }, { -2, 0 }, { -1, 0 }, { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 } },
}
for name, offsets in SHAPES do
	local list = table.create(30, 0)
	for c = 1, 5 do
		for r = 1, 5 do
			local m = 0
			for _, o in offsets do
				local c2, r2 = c + o[1], r + o[2]
				if c2 >= 1 and c2 <= 5 and r2 >= 1 and r2 <= 5 then
					m = bor(m, lshift(1, Board.cell(c2, r2)))
				end
			end
			list[Board.cell(c, r) + 1] = m
		end
	end
	NEAR[name] = list
end
Board.NEAR = NEAR

-- 表示・テスト用。上の段から "." 空 / "1" "2" / "o" 石 / "*" にじ。
function Board.show(s: any): string
	local lines = {}
	for r = 5, 1, -1 do
		local line = ""
		for c = 1, 5 do
			local bit = lshift(1, Board.cell(c, r))
			local a, b = band(s.a, bit) ~= 0, band(s.b, bit) ~= 0
			line ..= if a and b then "*" elseif a then "1" elseif b then "2" elseif band(s.stone, bit) ~= 0 then "o" else "."
		end
		table.insert(lines, line)
	end
	return table.concat(lines, "\n")
end

-- show と同じ書き方の文字列を状態に書き込む（テスト用。落とさない）。
function Board.read(s: any, text: string)
	for _, k in Board.LAYERS do
		s[k] = 0
	end
	local r = 5
	for line in string.gmatch(text, "[%.12o%*]+") do
		assert(#line == 5 and r >= 1, "board text must be 5 lines of 5")
		for c = 1, 5 do
			local ch, bit = string.sub(line, c, c), lshift(1, Board.cell(c, r))
			if ch == "1" or ch == "*" then
				s.a = bor(s.a, bit)
			end
			if ch == "2" or ch == "*" then
				s.b = bor(s.b, bit)
			end
			if ch == "o" then
				s.stone = bor(s.stone, bit)
			end
		end
		r -= 1
	end
	assert(r == 0, "board text must have 5 lines")
end

return Board
