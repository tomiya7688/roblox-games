-- 置く・変えるアイテム（担当: 置く/降らせる/浮かせる/お守り/消す/色替え/印/時限）。
return {
	{
		id = "plKotei", name = "くっつきコマ", desc = "この手番で続けて置くコマは、下が抜けても落ちない",
		cost = 8, rarity = "common", free = true,
		effects = { { op = "empower", marks = { "fix" } } },
	},
	{
		id = "plIshiKiri", name = "いしけし", desc = "選んだ石を1個消す",
		cost = 11, rarity = "common", free = true,
		targets = { { kind = "cell", who = "stone" } },
		effects = { { op = "remove", at = "t1", who = "stone" } },
	},
	{
		id = "plMamoriShirushi", name = "まもりのしるし", desc = "選んだ自分のコマに、消されず色も変えられない印をつける",
		cost = 8, rarity = "common", free = true,
		targets = { { kind = "cell", who = "mine" } },
		effects = { { op = "mark", at = "t1", who = "mine", mark = "guard" } },
	},
	{
		id = "plArare", name = "あられ", desc = "ランダムに選んだ別々の4列に、石を1個ずつ落とす（空きが足りなければその分だけ）",
		cost = 10, rarity = "common",
		effects = { { op = "rain", n = 4, as = "stone" } },
	},
	{
		id = "plKugi", name = "くぎ", desc = "選んだコマか石に、下が抜けても落ちない印をつける",
		cost = 9, rarity = "common",
		targets = { { kind = "cell", who = "piece" } },
		effects = { { op = "mark", at = "t1", mark = "fix" } },
	},
	{
		id = "plUkiIshi", name = "うきいし", desc = "空いている好きなマスに、落ちずに浮いたままの石を1個置く",
		cost = 11, rarity = "common",
		targets = { { kind = "cell", who = "empty" } },
		effects = { { op = "float", as = "stone" } },
	},
	{
		id = "plTokei", name = "じかんさし", desc = "選んだ相手のコマを、この手番の終わりに消す（お守りつきは残る）",
		cost = 14, rarity = "common",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "fuse", at = "t1", who = "enemy", turns = 1 } },
	},
	{
		id = "plKariAme", name = "かりあめ", desc = "ランダムに選んだ別々の2列に、相手の手番が終わると消える自分のコマを1個ずつ落とす",
		cost = 9, rarity = "uncommon",
		effects = { { op = "rain", n = 2, as = "me", timer = 2 } },
	},
	{
		id = "plKariKoma", name = "かりのコマ", desc = "選んだ列に、相手の手番が終わると消える自分のコマを1個置く",
		cost = 9, rarity = "uncommon",
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "place", col = "t1", as = "me", timer = 2 } },
	},
	{
		id = "plYuki", name = "ゆき", desc = "ランダムに選んだ別々の2列に、消されず色も変えられない自分のコマを1個ずつ落とす",
		cost = 14, rarity = "uncommon",
		effects = { { op = "rain", n = 2, as = "me", marks = { "guard" } } },
	},
	{
		id = "plIshikae", name = "いしかえ", desc = "選んだ相手のコマを石に変える（お守りつきは変わらない）",
		cost = 13, rarity = "uncommon",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "recolor", at = "t1", who = "enemy", to = "stone" } },
	},
	{
		id = "plBaraimari", name = "ばらまきタイマー", desc = "相手のコマを無作為に2個選び、この手番の終わりに消す（お守りつきは残る）",
		cost = 16, rarity = "uncommon",
		effects = { { op = "fuse", at = "all", who = "enemy", turns = 1, random = 2 } },
	},
	{
		id = "plAme", name = "あめ", desc = "ランダムに選んだ別々の3列に、自分のコマを1個ずつ落とす",
		cost = 21, rarity = "uncommon",
		effects = { { op = "rain", n = 3, as = "me" } },
	},
	{
		id = "plYaburi", name = "やぶり", desc = "選んだ相手のコマを、お守りつきでも消す",
		cost = 16, rarity = "superRare",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "remove", at = "t1", who = "enemy", pierce = true } },
	},
	{
		id = "plKugiuchi", name = "くぎうち", desc = "選んだ列にある自分のコマすべてに、下が抜けても落ちない印をつける",
		cost = 6, rarity = "uncommon",
		targets = { { kind = "column", who = "hasMine" } },
		effects = { { op = "mark", at = "t1", who = "mine", mark = "fix" } },
	},
	{
		id = "plBakuha", name = "じかんばくだん", desc = "選んだ相手のコマに時限を付ける。相手の手番が終わると、そのコマと上下左右のお守りつきでないコマが消える",
		cost = 17, rarity = "superRare",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "fuse", at = "t1", who = "enemy", turns = 2, boom = true } },
	},
	{
		id = "plArashi", name = "あらし", desc = "相手のコマを無作為に2個消す（お守りつきは残る）",
		cost = 20, rarity = "superRare",
		effects = { { op = "remove", at = "all", who = "enemy", random = 2 } },
	},
	{
		id = "plMamoriTate", name = "まもりのたて", desc = "選んだ列にある自分のコマすべてに、消されず色も変えられない印をつける",
		cost = 8, rarity = "superRare",
		targets = { { kind = "column", who = "hasMine" } },
		effects = { { op = "mark", at = "t1", who = "mine", mark = "guard" } },
	},
	{
		id = "plNiji", name = "にじのコマ", desc = "選んだ列に、自分と相手の両方の色になるコマを1個置く",
		cost = 8, rarity = "superRare",
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "place", col = "t1", as = "wild" } },
	},
	{
		id = "plJujikiri", name = "じゅうじぎり", desc = "選んだ相手のコマと、その上下左右の相手のコマを消す（お守りつきは残る）",
		cost = 21, rarity = "superRare",
		targets = { { kind = "cell", who = "enemy" } },
		effects = { { op = "remove", at = "t1.cross", who = "enemy" } },
	},
	{
		id = "plGyakuten", name = "ぎゃくてん", desc = "選んだマスと同じ列にあるコマの色を、敵味方で反転する（お守りつきは変わらない）",
		cost = 22, rarity = "superRare",
		targets = { { kind = "cell", who = "piece" } },
		effects = { { op = "recolor", at = "t1.col", to = "swap" } },
	},
	{
		id = "plFuwa", name = "ふわふわコマ", desc = "空いている好きなマスに、落ちずに浮いたままの自分のコマを1個置く",
		cost = 14, rarity = "legendary",
		targets = { { kind = "cell", who = "empty" } },
		effects = { { op = "float", as = "me" } },
	},
	{
		id = "plYokokiri", name = "よこぎり", desc = "選んだ段にある相手のコマを全部消す（お守りつきは残る）",
		cost = 15, rarity = "legendary",
		targets = { { kind = "row", who = "nonEmpty" } },
		effects = { { op = "remove", at = "t1", who = "enemy" } },
	},
}
