-- プレイヤーのおばけ所持・図鑑・仲間。すべて新しい値を返し、入力は変更しない。
local Types = require("./Types")
local Config = require("./Config")

type GhostDef = Types.GhostDef

export type ProfileData = {
	version: number,
	nextUid: number,
	owned: { [string]: string },
	dex: { [string]: boolean },
	followers: { string },
	session: string?, -- 読み込みごとの印。Persistence が付けて保存時に照合する
}

local Profile = {}

local function copy(p: ProfileData): ProfileData
	local owned, dex, followers = {}, {}, {}
	for uid, id in p.owned do
		owned[uid] = id
	end
	for id, seen in p.dex do
		dex[id] = seen
	end
	for i, uid in p.followers do
		followers[i] = uid
	end
	return {
		version = p.version,
		nextUid = p.nextUid,
		owned = owned,
		dex = dex,
		followers = followers,
		session = p.session,
	}
end

-- 「1種類1人1匹まで」のレア度か。
local function isUnique(def: GhostDef): boolean
	return def.rarity == "superRare" or def.rarity == "legendary"
end

function Profile.new(): ProfileData
	return { version = 1, nextUid = 1, owned = {}, dex = {}, followers = {} }
end

-- def を捕まえてよいか。superRare / legendary は同じ id を既に持っていれば不可。
function Profile.canCapture(p: ProfileData, def: GhostDef): boolean
	if not isUnique(def) then
		return true
	end
	for _, id in p.owned do
		if id == def.id then
			return false
		end
	end
	return true
end

-- def を所持に加える。uid を返す。上限に当たれば (元のp, nil)。
-- 仲間が MAX_FOLLOWERS 未満なら自動で仲間にも加える。
function Profile.add(p: ProfileData, def: GhostDef): (ProfileData, string?)
	if not Profile.canCapture(p, def) then
		return p, nil
	end
	local q = copy(p)
	local uid = tostring(q.nextUid)
	q.nextUid += 1
	q.owned[uid] = def.id
	q.dex[def.id] = true
	if #q.followers < Config.MAX_FOLLOWERS then
		table.insert(q.followers, uid)
	end
	return q, uid
end

-- uid のおばけを逃がす。逃がした ghostId を返す。無ければ (元のp, nil)。
-- 図鑑の記録は残し、仲間からも外す。
function Profile.release(p: ProfileData, uid: string): (ProfileData, string?)
	local id = p.owned[uid]
	if id == nil then
		return p, nil
	end
	local q = copy(p)
	q.owned[uid] = nil
	local kept = {}
	for _, f in q.followers do
		if f ~= uid then
			table.insert(kept, f)
		end
	end
	q.followers = kept
	return q, id
end

-- 仲間を uids に置き換える。次のいずれかなら (元のp, false)。
-- 入力が表でない / キーが 1..件数 の整数でない（文字列キーや穴あき）/ 要素が文字列でない
-- / 6件以上 / 重複 / 未所持。
function Profile.setFollowers(p: ProfileData, uids: { string }): (ProfileData, boolean)
	if type(uids) ~= "table" then
		return p, false
	end
	-- キーを全部数える。整数キー 1..MAX_FOLLOWERS 以外が1つでもあれば不正。
	local count = 0
	for k, v in uids do
		if type(k) ~= "number" or k % 1 ~= 0 or k < 1 or k > Config.MAX_FOLLOWERS then
			return p, false
		end
		if type(v) ~= "string" then
			return p, false
		end
		count += 1
	end
	if count > Config.MAX_FOLLOWERS then
		return p, false
	end
	-- 件数ぶん 1..count が揃っているか（穴あき不可）。
	local seen = {}
	local followers = {}
	for i = 1, count do
		local uid = uids[i]
		if uid == nil or seen[uid] or p.owned[uid] == nil then
			return p, false
		end
		seen[uid] = true
		followers[i] = uid
	end
	local q = copy(p)
	q.followers = followers
	return q, true
end

return Profile
