-- テストの場面作り。
local Board = require("../src/shared/Board")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local lib = require("./lib")

local kit = {}

-- 効果だけを試すアイテムを作る
function kit.item(id: string, effects: { any }, extra: any?): any
	local def = { id = id, name = id, desc = id, cost = 10, rarity = "common", effects = effects }
	for k, v in extra or {} do
		def[k] = v
	end
	return def
end

-- 手札 hand1/hand2（id）と盤を指定した、3手番目・プレイヤー1の番の状態。
-- defs を省くと本物のアイテムを使う。山は空（deck1/deck2 で指定可。最後が次に引く札）。
function kit.state(opt: any): any
	local set = ItemSet.build(opt.defs or Items.defs)
	local s: any = Engine.new(set, {}, {}, opt.seed or 1, 1)
	Board.read(s, if opt.board and opt.board ~= "" then opt.board else ".....\n.....\n.....\n.....\n.....")
	for _, key in { "hand1", "hand2", "deck1", "deck2" } do
		local list = {}
		for i, id in opt[key] or {} do
			list[i] = assert(set.byId[id], id)
		end
		s[key] = list
	end
	s.dn1, s.dn2 = #s.deck1, #s.deck2
	s.turn, s.p = opt.turn or 3, opt.p or 1
	return s
end

function kit.use(s: any, id: string, t1: number?, t2: number?): number
	return Engine.useAction(s.set.byId[id], t1, t2)
end

-- 合法であることを確かめてから適用した、新しい状態
function kit.play(s: any, action: number): any
	if not Engine.isLegal(s, action) then
		error(`action {action} is not legal`, 2)
	end
	return Engine.next(s, action)
end

-- 効果だけのアイテムを、手番1のプレイヤーが使った後の状態。使えなければ nil。board="" は空の盤
function kit.run(board: string, effects: { any }, extra: any?, t1: number?, t2: number?, setup: ((any) -> ())?): any
	local s = kit.state({ board = board, defs = { kit.item("x", effects, extra) }, hand1 = { "x" } })
	if setup then
		setup(s)
	end
	local action = kit.use(s, "x", t1, t2)
	return if Engine.isLegal(s, action) then Engine.next(s, action) else nil
end

function kit.board(s: any, text: string)
	local got = Board.show(s)
	local want = string.gsub(text, "%s+", "\n")
	want = string.match(want, "^\n?(.-)\n?$") :: string
	if got ~= want then
		error(`board mismatch\nwant:\n{want}\ngot:\n{got}`, 2)
	end
end

function kit.count(s: any, id: string): number
	local n = 0
	for _, action in Engine.legal(s) do
		if action // 65536 == s.set.byId[id] then
			n += 1
		end
	end
	return n
end

kit.lib = lib
return kit
