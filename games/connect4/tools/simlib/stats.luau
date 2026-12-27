-- 集計の数式。値はすべて 0〜1 の割合（表示側で%にする）。
local Stats = {}

local Z = 1.959964
Stats.Z = Z

-- 割合の95%区間（Wilson）。
function Stats.wilson(k: number, n: number): (number, number)
	if n == 0 then
		return 0, 1
	end
	local p, z2 = k / n, Z * Z
	local mid = (p + z2 / (2 * n)) / (1 + z2 / n)
	local half = Z * math.sqrt(p * (1 - p) / n + z2 / (4 * n * n)) / (1 + z2 / n)
	return math.max(0, mid - half), math.min(1, mid + half)
end

-- まとまり（デッキの組）ごとの 合計 sums[i] と 件数 counts[i] から、割合とその標準誤差。
-- 同じ組の中の対局は独立ではないので、組を単位にする。
function Stats.ratio(sums: { number }, counts: { number }): (number, number, number)
	local g, s, n = 0, 0, 0
	for i, c in counts do
		if c > 0 then
			g += 1
			s += sums[i]
			n += c
		end
	end
	if n == 0 then
		return 0, math.huge, 0
	end
	local p = s / n
	if g < 2 then
		return p, math.huge, n
	end
	local q = 0
	for i, c in counts do
		if c > 0 then
			local e = sums[i] - p * c
			q += e * e
		end
	end
	return p, math.sqrt(q * g / (g - 1)) / n, n
end

-- 対称な正定値行列の逆行列（Gauss-Jordan）。
function Stats.inverse(a: { { number } }): { { number } }
	local n = #a
	local m, inv = {}, {}
	for i = 1, n do
		m[i] = table.clone(a[i])
		inv[i] = table.create(n, 0)
		inv[i][i] = 1
	end
	for c = 1, n do
		local pivot = c
		for r = c + 1, n do
			if math.abs(m[r][c]) > math.abs(m[pivot][c]) then
				pivot = r
			end
		end
		m[c], m[pivot], inv[c], inv[pivot] = m[pivot], m[c], inv[pivot], inv[c]
		local d = m[c][c]
		assert(math.abs(d) > 1e-12, "singular matrix")
		for k = 1, n do
			m[c][k] /= d
			inv[c][k] /= d
		end
		for r = 1, n do
			local f = m[r][c]
			if r ~= c and f ~= 0 then
				local mr, mc, ir, ic = m[r], m[c], inv[r], inv[c]
				for k = 1, n do
					mr[k] -= f * mc[k]
					ir[k] -= f * ic[k]
				end
			end
		end
	end
	return inv
end

-- y = Σ x[i]β[i] の回帰。rows = { { idx = {...}, val = {...}, y = 数 } }（0でない x だけ）
-- デッキの枚数は両者同じで Σx = 0 なので、Σβ = 0（平均的なカードとの差）にそろえる。
-- 返り値: β と、その標準誤差（不均一分散に強い推定）。
function Stats.regress(rows: { any }, n: number, ridge: number?): ({ number }, { number })
	local a, b = {}, table.create(n, 0)
	for i = 1, n do
		a[i] = table.create(n, 1) -- 全要素の1が Σβ=0 の制約
		a[i][i] += ridge or 1
	end
	for _, row in rows do
		for k, i in row.idx do
			b[i] += row.val[k] * row.y
			for l, j in row.idx do
				a[i][j] += row.val[k] * row.val[l]
			end
		end
	end
	local inv = Stats.inverse(a)
	local beta = table.create(n, 0)
	for i = 1, n do
		for j = 1, n do
			beta[i] += inv[i][j] * b[j]
		end
	end
	local meat = {}
	for i = 1, n do
		meat[i] = table.create(n, 0)
	end
	for _, row in rows do
		local e = row.y
		for k, i in row.idx do
			e -= row.val[k] * beta[i]
		end
		local e2 = e * e
		for k, i in row.idx do
			for l, j in row.idx do
				meat[i][j] += e2 * row.val[k] * row.val[l]
			end
		end
	end
	local se = table.create(n, 0)
	for i = 1, n do
		-- se²_i = v' M v（v = inv の i 行目）
		local v, q = inv[i], 0
		for j = 1, n do
			local mj, s = meat[j], 0
			for k = 1, n do
				s += mj[k] * v[k]
			end
			q += v[j] * s
		end
		se[i] = math.sqrt(math.max(0, q))
	end
	return beta, se
end

-- 重みつき直線あてはめ y = a + b x
function Stats.line(xs: { number }, ys: { number }, ws: { number }?): (number, number)
	local sw, sx, sy = 0, 0, 0
	for i, x in xs do
		local w = if ws then ws[i] else 1
		sw += w
		sx += w * x
		sy += w * ys[i]
	end
	local mx, my = sx / sw, sy / sw
	local sxx, sxy = 0, 0
	for i, x in xs do
		local w = if ws then ws[i] else 1
		sxx += w * (x - mx) ^ 2
		sxy += w * (x - mx) * (ys[i] - my)
	end
	local b = if sxx > 0 then sxy / sxx else 0
	return my - b * mx, b
end

-- コストの提案。強さ β がコストの直線 a + λc に乗れば、どの100コストのデッキも互角になる。
-- 直線より強い分（残差）だけ値上げ、弱い分だけ値下げする。
--   残差は、ばらつきの大きいものほど0に寄せる（経験ベイズ）。1回の変更は ±maxStep まで。
function Stats.pricing(costs: { number }, beta: { number }, se: { number }, opt: any?): any
	local o = opt or {}
	local minSlope, maxStep = o.minSlope or 0.003, o.maxStep or 6
	local n = #costs
	local meanSe2, meanB, varB = 0, 0, 0
	for i = 1, n do
		meanSe2 += se[i] ^ 2 / n
		meanB += beta[i] / n
	end
	for i = 1, n do
		varB += (beta[i] - meanB) ^ 2 / n
	end
	local tau2 = math.max(1e-4, varB - meanSe2)
	local ws = {}
	for i = 1, n do
		ws[i] = 1 / (se[i] ^ 2 + tau2)
	end
	local _, fitted = Stats.line(costs, beta, ws)
	local slope = math.max(minSlope, fitted)
	-- 傾きを下限に直した場合も、残差の重みつき平均は0にする
	local sw, sr = 0, 0
	for i = 1, n do
		sw += ws[i]
		sr += ws[i] * (beta[i] - slope * costs[i])
	end
	local intercept = sr / sw
	local res = {}
	for i = 1, n do
		res[i] = beta[i] - intercept - slope * costs[i]
	end
	local rmean2 = 0
	for i = 1, n do
		rmean2 += res[i] ^ 2 / n
	end
	local rtau2 = math.max(0, rmean2 - meanSe2)
	local delta = {}
	for i = 1, n do
		local shrunk = if rtau2 + se[i] ^ 2 > 0 then res[i] * rtau2 / (rtau2 + se[i] ^ 2) else 0
		local d = math.clamp(math.round(shrunk / slope), -maxStep, maxStep)
		delta[i] = math.clamp(costs[i] + d, o.minCost or 1, o.maxCost or 50) - costs[i]
	end
	return { slope = slope, fitted = fitted, intercept = intercept, residual = res, delta = delta }
end

return Stats
