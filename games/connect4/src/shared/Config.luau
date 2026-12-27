-- ルールの数値。1か所にまとめる。
return table.freeze({
	size = 5,
	deckSize = 10,
	startHand = 5,
	maxDeckCost = 100,
	maxCopies = 2,
	minCost = 1,
	maxCost = 50,
	itemFreeTurns = 2, -- 最初の2手番（各プレイヤー1回ずつ）は手札を使えない
	maxTurns = 120, -- 保険。ここまで来たら盤が埋まったときと同じ判定で終える
	-- 並び順 = レア度の低い順
	rarities = table.freeze({ "common", "uncommon", "superRare", "legendary" }),
	rarityNames = table.freeze({
		common = "ふつう",
		uncommon = "めずらしい",
		superRare = "超レア",
		legendary = "伝説",
	}),
})
