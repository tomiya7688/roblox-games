-- 制限・わな・防御の23種（ct_ で始まる）。相手の手番を縛る、わなを張る、制限を解く。
return {
	{
		id = "ctKinshi", name = "じゅもん封じ", desc = "相手は次の2回の手番、アイテムを使えない",
		cost = 13, rarity = "uncommon",
		effects = { { op = "banItem", who = "enemy", turns = 2 } },
	},
	{
		id = "ctReset", name = "かんたんリセット", desc = "自分にかかった制限とわなをすべて消す。この札は手番を使わない",
		cost = 7, rarity = "common", free = true,
		effects = { { op = "cleanse" } },
	},
	{
		id = "ctHikitome", name = "ドロー止め", desc = "相手は次の2回の手番、山から引けない。この札は手番を使わない",
		cost = 14, rarity = "uncommon", free = true,
		effects = { { op = "banDraw", who = "enemy", turns = 2 } },
	},
	{
		id = "ctKuchi", name = "かち止め", desc = "相手は次の手番、4目を完成させられない",
		cost = 10, rarity = "common",
		effects = { { op = "banWin", who = "enemy" } },
	},
	{
		id = "ctYuzure", name = "ゆずれない壁", desc = "相手は次の手番、4目を完成させられない。この札は手番を使わない",
		cost = 16, rarity = "superRare", free = true,
		effects = { { op = "banWin", who = "enemy" } },
	},
	{
		id = "ctIkkai", name = "お昼寝タイム", desc = "相手の次の手番を休みにする。自分の次の手番は4目を完成させられない",
		cost = 15, rarity = "uncommon",
		effects = { { op = "skip", who = "enemy" }, { op = "banWin", who = "me" } },
	},
	{
		id = "ctRyuu", name = "ねむり鳥", desc = "相手の次の手番を休みにする。自分の次の手番は4目を完成させられない。この札は手番を使わない",
		cost = 20, rarity = "legendary", free = true,
		effects = { { op = "skip", who = "enemy" }, { op = "banWin", who = "me" } },
	},
	{
		id = "ctIshi", name = "いしころ化の粉", desc = "相手は次の手番、置くコマが石になる（お守りつきは除く）",
		cost = 9, rarity = "common",
		effects = { { op = "petrify", who = "enemy" } },
	},
	{
		id = "ctIshi2", name = "石化の大あらし", desc = "相手は次の2回の手番、置くコマが石になる（お守りつきは除く）",
		cost = 18, rarity = "superRare",
		effects = { { op = "petrify", who = "enemy", turns = 2 } },
	},
	{
		id = "ctFuusa", name = "はしっこ封鎖", desc = "相手は次の手番、左端と右端の列に置けない",
		cost = 11, rarity = "uncommon",
		effects = { { op = "block", who = "enemy", cols = "edges" } },
	},
	{
		id = "ctFuusaOnly", name = "ひとつだけ通行許可", desc = "相手は次の手番、選んだ列以外に置けない",
		cost = 19, rarity = "superRare",
		targets = { { kind = "column", who = "enemyOpen" } },
		effects = { { op = "block", who = "enemy", cols = "t1", only = true } },
	},
	{
		id = "ctJama", name = "じゃま棒", desc = "相手は次の2回の手番、選んだ列に置けない",
		cost = 17, rarity = "superRare",
		targets = { { kind = "column", who = "enemyOpen" } },
		effects = { { op = "block", who = "enemy", cols = "t1", turns = 2 } },
	},
	{
		id = "ctWana", name = "いしわな", desc = "選んだ列にわなを置く。相手がその列にコマを置くと、そのコマは石になる",
		cost = 8, rarity = "common",
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "trap", col = "t1", kind = "stone", who = "enemy" } },
	},
	{
		id = "ctJigoku", name = "きえるわな", desc = "選んだ列にわなを置く。相手がその列にコマを置くと、そのコマは消える",
		cost = 14, rarity = "uncommon",
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "trap", col = "t1", kind = "vanish", who = "enemy" } },
	},
	{
		id = "ctUbai", name = "のっとりわな", desc = "選んだ列にわなを置く。相手がその列にコマを置くと、そのコマは自分の色になる",
		cost = 20, rarity = "legendary",
		targets = { { kind = "column", who = "open" } },
		effects = { { op = "trap", col = "t1", kind = "steal", who = "enemy" } },
	},
	{
		id = "ctKiyome", name = "きれいきれい", desc = "自分にかかった制限とわなをすべて消す",
		cost = 6, rarity = "common",
		effects = { { op = "cleanse" } },
	},
	{
		id = "ctMamori", name = "ぼうぎょの札", desc = "次に相手が使うアイテムを1回無効にする（重ねがけはできない）。この札は手番を使わない",
		cost = 12, rarity = "uncommon", free = true,
		effects = { { op = "ward" } },
	},
	{
		id = "ctYoroi", name = "まもりのよろい", desc = "自分にかかった制限とわなをすべて消し、次に相手が使うアイテムを1回無効にする",
		cost = 16, rarity = "uncommon",
		effects = { { op = "cleanse" }, { op = "ward" } },
	},
	{
		id = "ctFuuji", name = "ふうじの巻物", desc = "相手は次の手番、アイテムを使えず、置くコマが石になる（お守りつきは除く）。この札は手番を使わない",
		cost = 15, rarity = "superRare", free = true,
		effects = { { op = "banItem", who = "enemy" }, { op = "petrify", who = "enemy" } },
	},
	{
		id = "ctFutase", name = "ふたつ封じ", desc = "相手は次の手番、アイテムも山からの引きもできない",
		cost = 16, rarity = "uncommon",
		effects = { { op = "banItem", who = "enemy" }, { op = "banDraw", who = "enemy" } },
	},
	{
		id = "ctItemkachi", name = "アイテムとかち封じ", desc = "相手は次の手番、アイテムを使えず、4目も完成させられない",
		cost = 14, rarity = "uncommon",
		effects = { { op = "banItem", who = "enemy" }, { op = "banWin", who = "enemy" } },
	},
	{
		id = "ctNagai", name = "ながいじゅもん封じ", desc = "相手は次の3回の手番、アイテムを使えない",
		cost = 22, rarity = "legendary",
		effects = { { op = "banItem", who = "enemy", turns = 3 } },
	},
	{
		id = "ctZenbu", name = "ぜんぶダメ！", desc = "相手は次の手番、アイテムも山からの引きも4目の完成もできない",
		cost = 22, rarity = "legendary",
		effects = { { op = "banItem", who = "enemy" }, { op = "banDraw", who = "enemy" }, { op = "banWin", who = "enemy" } },
	},
}
