-- 共通の型定義。実行時の値は持たない。
export type V3 = { x: number, y: number, z: number }

export type Rarity = "common" | "uncommon" | "superRare" | "legendary"

export type GhostDef = {
	id: string,
	name: string,
	rarity: Rarity,
	family: string,
	quota: number,
	periodSec: number,
	perServer: number,
	availability: "always" | "seasonal" | "event",
	bright: boolean,
}

return {}
