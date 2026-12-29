-- 設計書の10種。初期デッキはこの中から組む。
return {
	{
		id = "charm", name = "お守りコマ", desc = "この手番で置くコマは、消されず色も変えられない",
		cost = 8, rarity = "common", free = true,
		effects = { { op = "empower", marks = { "guard" } } },
	},
	{
		id = "seal", name = "道具封じ", desc = "相手は次の手番、アイテムを使えない",
		cost = 9, rarity = "common", free = true,
		effects = { { op = "banItem" } },
	},
	{
		id = "blockade", name = "封鎖", desc = "相手は次の手番、選んだ列に置けない",
		cost = 10, rarity = "common", free = true,
		targets = { { kind = "column", who = "enemyOpen" } },
		effects = { { op = "block", cols = "t1" } },
	},
	{
		id = "pullout", name = "底抜き", desc = "選んだ列の一番下のコマを消す",
		cost = 14, rarity = "common",
		targets = { { kind = "column", who = "nonEmpty" } },
		effects = { { op = "remove", at = "t1.bottom" } },
	},
	{
		id = "pebble", name = "石ころ", desc = "どちらのものでもない石を1個落とす",
		cost = 15, rarity = "uncommon", free = true,
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "place", col = "t1", as = "stone" } },
	},
	{
		id = "slide", name = "横ずらし", desc = "1つの段を横に1マスずらす。端のコマは反対側へ",
		cost = 16, rarity = "uncommon",
		targets = { { kind = "row" }, { kind = "side" } },
		effects = { { op = "shiftRow", row = "t1", side = "t2" } },
	},
	{
		id = "bomb", name = "爆弾", desc = "好きなコマか石を1個消す",
		cost = 15, rarity = "uncommon",
		targets = { { kind = "cell", who = "piece" } },
		effects = { { op = "remove", at = "t1" } },
	},
	{
		id = "double", name = "2回置き", desc = "コマを2個置く。ただし、この2個で4目は作れない",
		cost = 21, rarity = "superRare",
		targets = { { kind = "column", who = "open" }, { kind = "column", who = "open" } },
		rel = "atMost",
		effects = { { op = "place", col = "t1", noWin = true }, { op = "place", col = "t2", noWin = true } },
	},
	{
		id = "spin", name = "盤回し", desc = "盤を左か右に90度回す。コマは落ちて積み直される",
		cost = 12, rarity = "superRare",
		targets = { { kind = "side" } },
		effects = { { op = "rotate", side = "t1" } },
	},
	{
		id = "betray", name = "寝返り", desc = "相手のコマ1個を自分の色にする",
		cost = 20, rarity = "legendary",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "recolor", at = "t1", who = "enemy", to = "me" } },
	},
}
