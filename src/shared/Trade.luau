-- おばけの1対1トレード（純粋な Luau）。
-- 同じレア度どうしのみ交換でき、超レア・伝説の所持上限（1種類1人1匹）を守る。
local Profile = require("./Profile")
local Types = require("./Types")

type GhostDef = Types.GhostDef
type ProfileData = Profile.ProfileData

local Trade = {}

-- 2人のプロフィール間で uidA <-> uidB を原子的に交換した新しい2つのプロフィールを返す。
-- 不正な場合は (pA, pB, false, 理由) を返し、元のデータは変更しない。
function Trade.swap(
	pA: ProfileData,
	uidA: string,
	pB: ProfileData,
	uidB: string,
	defsById: { [string]: GhostDef }
): (ProfileData, ProfileData, boolean, string?)
	if pA == pB then
		return pA, pB, false, "samePlayer"
	end
	local idA = pA.owned[uidA]
	if idA == nil then
		return pA, pB, false, "notOwnedA"
	end
	local idB = pB.owned[uidB]
	if idB == nil then
		return pA, pB, false, "notOwnedB"
	end
	local defA = defsById[idA]
	local defB = defsById[idB]
	if not defA or not defB then
		return pA, pB, false, "unknownGhost"
	end
	if defA.rarity ~= defB.rarity then
		return pA, pB, false, "rarityMismatch"
	end

	-- まず各自の手持ちから出したおばけを外してから受け取り上限を確認する
	local tmpA = Profile.release(pA, uidA)
	local tmpB = Profile.release(pB, uidB)

	if not Profile.canCapture(tmpA, defB) then
		return pA, pB, false, "capA"
	end
	if not Profile.canCapture(tmpB, defA) then
		return pA, pB, false, "capB"
	end

	local nextA, newUidA = Profile.add(tmpA, defB)
	if not newUidA then
		return pA, pB, false, "capA"
	end
	local nextB, newUidB = Profile.add(tmpB, defA)
	if not newUidB then
		return pA, pB, false, "capB"
	end

	return nextA, nextB, true, nil
end

return Trade
