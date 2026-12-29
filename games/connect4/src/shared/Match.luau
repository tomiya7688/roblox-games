-- 対局セッション進行（純粋な Luau）。Engine / View を包み、タイマー・連続時間切れ・切断・CPU対戦を扱う。
-- 時刻（now）と乱数は外から渡せるので、Roblox なしでテストできる。
local Engine = require("./Engine")
local Rng = require("./Rng")
local View = require("./View")

export type Mode = "pvp" | "cpu"

export type MatchConfig = {
	turnSeconds: number,
	maxTimeouts: number,
}

export type MatchState = {
	mode: Mode,
	state: any,
	config: MatchConfig,
	startedAt: number,
	turnStartedAt: number,
	timeouts: { number },
	rng: number,
	over: number, -- 0=対局中 1/2=勝者 3=引き分け
	why: string, -- "" / line / tiebreak / limit / timeout / forfeit / abort
	recorded: boolean,
}

local Match = {}

Match.defaults = table.freeze({
	turnSeconds = 30,
	maxTimeouts = 3,
})

function Match.new(
	set: any,
	deck1: { string },
	deck2: { string },
	seed: number,
	opts: { mode: Mode?, first: number?, now: number?, config: MatchConfig? }?
): MatchState
	local o = opts or {}
	local now = o.now or 0
	local cfg = o.config or Match.defaults
	return {
		mode = o.mode or "pvp",
		state = Engine.new(set, deck1, deck2, seed, o.first),
		config = cfg,
		startedAt = now,
		turnStartedAt = now,
		timeouts = { 0, 0 },
		rng = Rng.seed(seed + 1013904223),
		over = 0,
		why = "",
		recorded = false,
	}
end

local function isLegal(legal: { number }, action: number): boolean
	for _, a in legal do
		if a == action then
			return true
		end
	end
	return false
end

local function syncEngineOver(m: MatchState)
	if m.state.over ~= 0 then
		m.over = m.state.over
		m.why = m.state.why
		m.recorded = true
	end
end

-- プレイヤー seat の操作を検証して適用する。
-- expectedTurn を渡すと、古い画面から届いた遅れた操作を拒否できる。
function Match.submit(m: MatchState, seat: number, action: number, now: number, expectedTurn: number?): (boolean, string?)
	if m.over ~= 0 then
		return false, "over"
	end
	if seat ~= 1 and seat ~= 2 then
		return false, "seat"
	end
	if m.state.p ~= seat then
		return false, "notYourTurn"
	end
	if expectedTurn ~= nil and expectedTurn ~= m.state.turn then
		return false, "staleTurn"
	end
	local legal = Engine.legal(m.state)
	if not isLegal(legal, action) then
		return false, "illegal"
	end

	local prevTurn = m.state.turn
	local prevPlayer = m.state.p
	Engine.apply(m.state, action)
	m.timeouts[seat] = 0
	if m.state.turn ~= prevTurn or m.state.p ~= prevPlayer then
		m.turnStartedAt = now
	end
	syncEngineOver(m)
	return true
end

-- 残り時間（秒）。0未満にはならない。
function Match.remaining(m: MatchState, now: number): number
	if m.over ~= 0 then
		return 0
	end
	local left = m.config.turnSeconds - (now - m.turnStartedAt)
	return if left > 0 then left else 0
end

-- 時間切れを処理する。起きていなければ false。
-- 時間切れ時はカードを消費せず、置ける列にランダムで置く（無ければ PASS）。
-- maxTimeouts 回連続で時間切れになったらそのプレイヤーの負け。
function Match.tick(m: MatchState, now: number): (boolean, number?)
	if m.over ~= 0 then
		return false, nil
	end
	if now - m.turnStartedAt < m.config.turnSeconds then
		return false, nil
	end

	local seat = m.state.p
	m.timeouts[seat] += 1
	if m.timeouts[seat] >= m.config.maxTimeouts then
		m.over = if seat == 1 then 2 else 1
		m.why = "timeout"
		m.recorded = true
		return true, nil
	end

	local choices = Engine.legal(m.state, true)
	m.rng = Rng.next(m.rng)
	local picked = choices[m.rng % #choices + 1]
	Engine.apply(m.state, picked)
	m.turnStartedAt = now
	syncEngineOver(m)
	return true, picked
end

-- 切断・退席。対人戦は相手勝利で記録、CPU戦は記録なしの中断。
function Match.leave(m: MatchState, seat: number): boolean
	if m.over ~= 0 then
		return false
	end
	if seat ~= 1 and seat ~= 2 then
		return false
	end
	if m.mode == "cpu" then
		m.over = 0
		m.why = "abort"
		m.recorded = false
	else
		m.over = if seat == 1 then 2 else 1
		m.why = "forfeit"
		m.recorded = true
	end
	return true
end

-- 決着済みか（中断 abort を含む）。
function Match.isFinished(m: MatchState): boolean
	return m.over ~= 0 or m.why == "abort"
end

-- 指定した席から見える安全な情報だけを返す（相手の手札・山順・乱数は含まない）。
function Match.viewFor(m: MatchState, seat: number, now: number)
	return {
		view = View.of(m.state, seat),
		mode = m.mode,
		turn = m.state.turn,
		remaining = Match.remaining(m, now),
		timeouts = { m.timeouts[1], m.timeouts[2] },
		over = m.over,
		why = m.why,
		recorded = m.recorded,
	}
end

function Match.result(m: MatchState)
	return {
		over = m.over,
		winner = if m.over == 1 or m.over == 2 then m.over else nil,
		why = m.why,
		recorded = m.recorded,
		turns = m.state.turn,
	}
end

return Match
