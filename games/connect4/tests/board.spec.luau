local Board = require("../src/shared/Board")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq

local function mask(text: string): number
	local s: any = {}
	Board.read(s, text)
	return s.a
end

test("board: every one of the 28 lines wins, and 3 in a row does not", function()
	local lines = 0
	for c = 1, 5 do
		for r = 1, 5 do
			for _, d in { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } } do
				local ec, er = c + d[1] * 3, r + d[2] * 3
				if ec <= 5 and er >= 1 and er <= 5 then
					local m, three = 0, 0
					for i = 0, 3 do
						three = m
						m = bit32.bor(m, bit32.lshift(1, Board.cell(c + d[1] * i, r + d[2] * i)))
					end
					eq(Board.hasLine(m), true)
					eq(Board.hasLine(three), false)
					eq(Board.countThrees(three), 1)
					eq(Board.countThrees(m), 0)
					lines += 1
				end
			end
		end
	end
	eq(lines, 28)
end)

test("board: lines do not wrap around edges", function()
	eq(Board.hasLine(mask("11...\n.....\n.....\n.....\n...11")), false)
	-- 列1の4,5段目と列2の1,2段目はつながらない
	eq(Board.hasLine(mask("1....\n1....\n.....\n.1...\n.1...")), false)
end)

test("board: winCells matches trying every cell", function()
	local x = 12345
	for _ = 1, 3000 do
		x = (x * 1103515 + 12345) % 2147483648
		local m = bit32.band(x, bit32.rshift(x, 3), Board.FIELD)
		if Board.hasLine(m) then
			continue
		end
		local want = 0
		for c = 1, 5 do
			for r = 1, 5 do
				local bit = bit32.lshift(1, Board.cell(c, r))
				if not bit32.btest(m, bit) and Board.hasLine(bit32.bor(m, bit)) then
					want += bit
				end
			end
		end
		eq(bit32.band(Board.winCells(m), bit32.bnot(m)), want)
	end
end)

test("board: settle drops pieces and keeps their order; fixed pieces hold others up", function()
	local s: any = {}
	Board.read(s, "1....\n.....\n2...o\n.....\n1....")
	Board.settle(s)
	kit.board(s, "..... ..... 1.... 2.... 1...o")
	Board.read(s, "1....\n2....\n.....\n.....\n.....")
	s.fix = bit32.lshift(1, Board.cell(1, 4))
	Board.settle(s)
	kit.board(s, "1.... 2.... ..... ..... .....")
end)

test("board: landing is on top of the highest piece", function()
	eq(Board.landing(0, 3), bit32.lshift(1, Board.cell(3, 1)))
	eq(Board.landing(bit32.lshift(1, Board.cell(3, 4)), 3), bit32.lshift(1, Board.cell(3, 5)))
	eq(Board.landing(bit32.lshift(1, Board.cell(3, 5)), 3), 0)
end)

return true
