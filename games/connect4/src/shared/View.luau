--!native
--!optimize 2
-- 隠し情報。AIと画面には必ず View.of の結果だけを渡す（元の状態を渡すとカンニングになる）。
local Config = require("./Config")
local Rng = require("./Rng")

local View = {}

export type View = {
	me: number, -- 見ている人（1/2）
	public: any, -- 盤・手番・制限などの公開情報だけを写した状態。手札・山・rng・rev は入っていない
	hand: { number }, -- 自分の手札
	deck: { number }, -- 自分の山の中身。番号順に並べ替え済みで、引く順番は分からない
	revealed: { number }, -- 自分の手札のうち、相手に知られているカード
	enemyHandCount: number,
	enemyDeckCount: number,
	enemyKnown: { number }, -- 相手の手札のうち、自分が知っているカード
}

function View.of(s: any, me: number): View
	local mine, foe = tostring(me), tostring(3 - me)
	local public = table.clone(s)
	for _, k in { "hand1", "hand2", "deck1", "deck2", "dn1", "dn2", "rev1", "rev2", "rng" } do
		public[k] = nil
	end
	local deck = table.move(s["deck" .. mine], 1, s["dn" .. mine], 1, {})
	table.sort(deck)
	return {
		me = me,
		public = public,
		hand = table.clone(s["hand" .. mine]),
		deck = deck,
		revealed = table.clone(s["rev" .. mine]),
		enemyHandCount = #s["hand" .. foe],
		enemyDeckCount = s["dn" .. foe],
		enemyKnown = table.clone(s["rev" .. foe]),
	}
end

-- 見えている情報と矛盾しない「ありうる状態」を1つ作る。Engine でそのまま先読みできる。
-- 自分の山は切り直す。相手の見えないカードは次の順で決める:
--   decks: 相手が使っていそうなデッキ（id配列）の候補。使用済み・既知のカードと矛盾しないものから選ぶ
--   候補がなければ、全アイテムから同じカード2枚まで・コスト100以内で無作為に選ぶ
function View.guess(view: View, seed: number, decks: { { string } }?): any
	local s = table.clone(view.public)
	local set, x = s.set, Rng.seed(seed)
	local mine, foe = tostring(view.me), tostring(3 - view.me)

	local deck = table.clone(view.deck)
	x = Rng.shuffle(deck, x)
	s["hand" .. mine], s["deck" .. mine], s["dn" .. mine] = table.clone(view.hand), deck, #deck
	s["rev" .. mine] = table.clone(view.revealed)

	-- 相手の、すでに分かっているカード
	local known = {}
	for _, list in { s["used" .. foe], view.enemyKnown } do
		for _, card in list do
			known[card] = (known[card] or 0) + 1
		end
	end
	local need = view.enemyHandCount - #view.enemyKnown + view.enemyDeckCount
	local pool: { number }? = nil

	if decks and #decks > 0 then
		x = Rng.next(x)
		local start = x % #decks
		for i = 0, #decks - 1 do
			local left, rest = table.clone(known), {}
			for _, id in decks[(start + i) % #decks + 1] do
				local card = set.byId[id]
				if (left[card] or 0) > 0 then
					left[card] -= 1
				else
					table.insert(rest, card)
				end
			end
			local fits = #rest >= need
			for _, n in left do
				fits = fits and n == 0
			end
			if fits then
				x = Rng.shuffle(rest, x)
				pool = rest
				break
			end
		end
	end

	if not pool then
		local rest, budget, count = {}, Config.maxDeckCost, #set.items
		for card, n in known do
			budget -= set.defs[card].cost * n
		end
		for i = 1, need do
			local card
			for _ = 1, 8 do
				x = Rng.next(x)
				card = x % count + 1
				if (known[card] or 0) < Config.maxCopies and set.defs[card].cost <= math.max(budget / (need - i + 1) * 1.8, 5) then
					break
				end
			end
			known[card] = (known[card] or 0) + 1
			budget -= set.defs[card].cost
			table.insert(rest, card)
		end
		pool = rest
	end

	local cards = pool :: { number }
	local hand = table.clone(view.enemyKnown)
	local fromPool = view.enemyHandCount - #hand
	table.move(cards, 1, fromPool, #hand + 1, hand)
	local enemyDeck = table.move(cards, fromPool + 1, need, 1, {})
	s["hand" .. foe], s["deck" .. foe], s["dn" .. foe] = hand, enemyDeck, #enemyDeck
	s["rev" .. foe] = table.clone(view.enemyKnown)
	s.rng = Rng.next(x)
	return s
end

return View
