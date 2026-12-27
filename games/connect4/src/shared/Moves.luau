--!native
--!optimize 2
-- 「列に落とす」と、手番ごとの制限（封鎖など）の読み書き。Engine と Effects の両方が使う。
--
-- st1/st2 = そのプレイヤーの手番の制限。1手番10ビット×3手番（下位が次に来る/今の手番）。
--   0-4: 置けない列  5: アイテム禁止  6: 引き禁止  7: 4目完成禁止  8: 休み  9: 置いたコマが石になる
-- tr1/tr2 = そのプレイヤーが踏むと発動する列のわな。種類(石0/消える1/寝返り2)*5 + 列-1 のビット。
local Board = require("./Board")
local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, btest = bit32.lshift, bit32.rshift, bit32.btest
local landing, winCells, settle, clear = Board.landing, Board.winCells, Board.settle, Board.clear
local COL, TOP = Board.COL, Board.TOP

local Moves = {}

Moves.NO_ITEM, Moves.NO_DRAW, Moves.NO_WIN, Moves.SKIP, Moves.PETRIFY = 32, 64, 128, 256, 512
Moves.GUARD, Moves.FIX, Moves.DRILL, Moves.UNDER, Moves.BOMB = 1, 2, 4, 8, 16
-- 落とすものの種類
Moves.ME, Moves.ENEMY, Moves.STONE, Moves.WILD = 1, 2, 3, 4

-- 上が空いている列（5ビット）。封鎖は見ない。
local function freeCols(s: any): number
	-- 各列の一番上のビット(4,10,16,22,28)を 0〜4 に詰める
	local x = rshift(band(bnot(bor(s.a, s.b, s.stone)), TOP), 4)
	return band(bor(x, rshift(x, 5), rshift(x, 10), bor(rshift(x, 15), rshift(x, 20))), 31)
end
Moves.freeCols = freeCols

-- p が今/次の手番に置ける列（5ビット）。置ける列が0になる封鎖は無効。
local function openCols(s: any, p: number): number
	local free = freeCols(s)
	local open = band(free, bnot(if p == 1 then s.st1 else s.st2))
	return if open == 0 then free else open
end
Moves.openCols = openCols

-- p が普通に置くだけで4目になる列（5ビット）。cols の中だけ調べる。
function Moves.winningCols(s: any, p: number, cols: number): number
	local cells = winCells(if p == 1 then s.a else s.b)
	if cells == 0 then
		return 0
	end
	local occ, out = bor(s.a, s.b, s.stone), 0
	for c = 1, 5 do
		local bit = lshift(1, c - 1)
		if btest(cols, bit) and btest(cells, landing(occ, c)) then
			out += bit
		end
	end
	return out
end

-- p が列 col に kind を落とす。marks は GUARD などの和、timer は 0〜3。満杯なら false。
-- 自分のコマ（ME, WILD）だけが、わなと石化の影響を受ける。お守りつきなら受けない。
function Moves.drop(s: any, p: number, col: number, kind: number, marks: number, timer: number): boolean
	local bit = landing(bor(s.a, s.b, s.stone), col)
	if bit == 0 then
		return false
	end
	if kind == 1 or kind == 4 then
		local traps = if p == 1 then s.tr1 else s.tr2
		local hit = 0
		if traps ~= 0 then
			hit = band(rshift(traps, col - 1), 0x421)
			if hit ~= 0 then
				local rest = band(traps, bnot(lshift(0x421, col - 1)))
				if p == 1 then
					s.tr1 = rest
				else
					s.tr2 = rest
				end
			end
		end
		if not btest(marks, 1) then
			if btest(if p == 1 then s.st1 else s.st2, 512) then
				kind = 3
			end
			if hit ~= 0 then
				if btest(hit, 0x20) then
					return true -- 消えるわな。コマは盤に残らない
				elseif btest(hit, 1) then
					kind = 3
				elseif kind ~= 3 then
					kind = 2
				end
			end
		end
	end

	if btest(marks, 8) then
		-- 下から押し込む: 列全体を1段上げて一番下に入れる
		local cm = COL[col]
		for _, k in Board.LAYERS do
			local m = s[k]
			if m ~= 0 then
				s[k] = bor(band(m, bnot(cm)), lshift(band(m, cm), 1))
			end
		end
		bit = lshift(1, (col - 1) * 6)
	end

	if kind == 3 then
		s.stone = bor(s.stone, bit)
	else
		if kind == 4 or (kind == 1) == (p == 1) then
			s.a = bor(s.a, bit)
		end
		if kind == 4 or (kind == 1) ~= (p == 1) then
			s.b = bor(s.b, bit)
		end
	end
	if btest(marks, 1) then
		s.guard = bor(s.guard, bit)
	end
	if btest(marks, 2) then
		s.fix = bor(s.fix, bit)
	end
	if timer ~= 0 then
		if btest(timer, 1) then
			s.t0 = bor(s.t0, bit)
		end
		if btest(timer, 2) then
			s.t1 = bor(s.t1, bit)
		end
		if btest(marks, 16) then
			s.boom = bor(s.boom, bit)
		end
	end
	if btest(marks, 4) then
		local below = band(rshift(bit, 1), Board.FIELD, bnot(s.guard))
		if below ~= 0 then
			clear(s, below)
			settle(s)
		end
	end
	return true
end

-- 手番の制限を足す。slot 0 = 今/次に来る手番。足した結果が変われば true。
function Moves.restrict(s: any, p: number, flags: number, slot: number): boolean
	local key = if p == 1 then "st1" else "st2"
	local new = bor(s[key], lshift(flags, slot * 10))
	if new == s[key] then
		return false
	end
	s[key] = new
	return true
end

return Moves
