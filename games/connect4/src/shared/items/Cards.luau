-- カード操作のアイテム（引く・捨てる・もらう・戻す・増やす・見る・引き直す・手札交換）。
-- ID は cd + 英字（検査は英数字のみ許すため、アンダースコアは使わない）。
return {
	{
		id = "cdPeek", name = "のぞき見", desc = "相手の今の手札を見る。手番は使わない",
		cost = 4, rarity = "common", free = true,
		effects = { { op = "reveal" } },
	},
	{
		id = "cdDrawOne", name = "おかわり", desc = "山から1枚引く。手番を使う",
		cost = 5, rarity = "common",
		effects = { { op = "draw", who = "me", n = 1 } },
	},
	{
		id = "cdPickpocket", name = "すりとり", desc = "相手の手札から無作為に1枚もらう。手番を使う",
		cost = 6, rarity = "common",
		effects = { { op = "steal", n = 1 } },
	},
	{
		id = "cdMinusOne", name = "ひとつへらし", desc = "相手の手札から無作為に1枚捨てさせる。手番は使わない",
		cost = 7, rarity = "common", free = true,
		effects = { { op = "discard", who = "enemy", n = 1 } },
	},
	{
		id = "cdDiscardDraw", name = "すてて引く", desc = "自分の手札から選んだ1枚を捨て、山から1枚引く。手番を使う",
		cost = 7, rarity = "common",
		targets = { { kind = "hand", who = "any" } },
		effects = { { op = "discard", who = "me", card = "t1" }, { op = "draw", who = "me", n = 1 } },
	},
	{
		id = "cdReshuffle", name = "切りなおし", desc = "手札を全部山に戻して切り、同じ枚数を引き直す。手番を使う",
		cost = 8, rarity = "common",
		effects = { { op = "mulligan", who = "me", bonus = 0 } },
	},
	{
		id = "cdPutAway", name = "しまいこみ", desc = "相手の手札から無作為に2枚、山の一番下に戻す。手番を使う",
		cost = 9, rarity = "uncommon",
		effects = { { op = "putBack", who = "enemy", n = 2 } },
	},
	{
		id = "cdRecall", name = "もどし", desc = "使い終わった自分のカードのうち最後の1枚を手札に戻す。もどし系・コピー系は戻せない。手番を使う",
		cost = 9, rarity = "uncommon",
		effects = { { op = "recover" } },
	},
	{
		id = "cdPeekGrab", name = "のぞいてぬすむ", desc = "相手の手札を見てから、無作為に1枚もらう。手番を使う",
		cost = 9, rarity = "uncommon",
		effects = { { op = "reveal" }, { op = "steal", n = 1 } },
	},
	{
		id = "cdCastOff", name = "すてさせ", desc = "相手の手札から無作為に2枚捨てさせる。手番を使う",
		cost = 10, rarity = "uncommon",
		effects = { { op = "discard", who = "enemy", n = 2 } },
	},
	{
		id = "cdCopy", name = "コピー", desc = "自分の手札から選んだ1枚と同じカードを1枚増やす（もどし系・コピー系は増やせない）。手番を使う",
		cost = 10, rarity = "uncommon",
		targets = { { kind = "hand", who = "any" } },
		effects = { { op = "copy", card = "t1" } },
	},
	{
		id = "cdSeekFree", name = "たからさがし", desc = "山から手番を使わないアイテムを1枚探して引く。手番を使う",
		cost = 11, rarity = "uncommon",
		effects = { { op = "draw", who = "me", n = 1, only = "free" } },
	},
	{
		id = "cdLastStand", name = "さいごのふんばり", desc = "このカードを除いた手札が1枚以下のときだけ使える。山から2枚引く。手番は使わない",
		cost = 11, rarity = "uncommon", free = true,
		when = { cond = "handAtMost", n = 1 },
		effects = { { op = "draw", who = "me", n = 2 } },
	},
	{
		id = "cdEnemyRedraw", name = "あいてのひきなおし", desc = "相手の手札を全部山に戻して切り、1枚少なく引き直させる。手番を使う",
		cost = 12, rarity = "uncommon",
		effects = { { op = "mulligan", who = "enemy", bonus = -1 } },
	},
	{
		id = "cdMulliganPlus", name = "大ひきなおし", desc = "手札を全部山に戻して切り、同じ枚数より1枚多く引き直す。手番を使う",
		cost = 13, rarity = "superRare",
		effects = { { op = "mulligan", who = "me", bonus = 1 } },
	},
	{
		id = "cdRecallPick", name = "えらんでもどす", desc = "使い終わった自分のカードから1枚選んで手札に戻す。もどし系・コピー系は戻せない。手番を使う",
		cost = 14, rarity = "superRare",
		targets = { { kind = "used", who = "any" } },
		effects = { { op = "recover", card = "t1" } },
	},
	{
		id = "cdSteal2", name = "ぬすみぐい", desc = "相手より手札が2枚以上少ないときだけ使える。相手の手札から無作為に2枚もらう。手番を使う",
		cost = 15, rarity = "superRare",
		when = { cond = "handLess", n = 2 },
		effects = { { op = "steal", n = 2 } },
	},
	{
		id = "cdSwapAll", name = "てふだこうかん", desc = "お互いの手札を丸ごと交換する。手番を使う",
		cost = 15, rarity = "superRare",
		effects = { { op = "swapHands" } },
	},
	{
		id = "cdCopyDraw", name = "ふやしてひく", desc = "自分の手札から選んだ1枚と同じカードを1枚増やし、山から1枚引く（もどし系・コピー系は増やせない）。手番を使う",
		cost = 16, rarity = "superRare",
		targets = { { kind = "hand", who = "any" } },
		effects = { { op = "copy", card = "t1" }, { op = "draw", who = "me", n = 1 } },
	},
	{
		id = "cdSeekFreeQuick", name = "ただでさがす", desc = "山から手番を使わないアイテムを1枚探して引く。手番は使わない",
		cost = 16, rarity = "superRare", free = true,
		effects = { { op = "draw", who = "me", n = 1, only = "free" } },
	},
	{
		id = "cdHandSwapDraw", name = "てふだチェンジ", desc = "お互いの手札を丸ごと交換してから、山から1枚引く。手番を使う",
		cost = 19, rarity = "legendary",
		effects = { { op = "swapHands" }, { op = "draw", who = "me", n = 1 } },
	},
	{
		id = "cdBigThief", name = "大どろぼう", desc = "相手の手札から無作為に3枚もらう。手番を使う",
		cost = 22, rarity = "legendary",
		effects = { { op = "steal", n = 3 } },
	},
}
