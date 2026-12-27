--!native
--!optimize 2
-- 種つき乱数（xorshift32）。状態はただの数なので、ゲーム状態と一緒に複製できる。
local bxor, lshift, rshift = bit32.bxor, bit32.lshift, bit32.rshift

local Rng = {}

-- 任意の整数から、0でない初期状態を作る。近い種でも離れた値になるよう混ぜる。
function Rng.seed(n: number): number
	local x = bxor(n % 4294967296, 0x9E3779B9)
	for _ = 1, 4 do
		x = bxor(x, rshift(x, 15))
		x = (x * 2654435 + 1013904223) % 4294967296
	end
	return if x == 0 then 1 else x
end

function Rng.next(x: number): number
	x = bxor(x, lshift(x, 13))
	x = bxor(x, rshift(x, 17))
	return bxor(x, lshift(x, 5))
end

-- 配列をその場で切り、次の乱数状態を返す。
function Rng.shuffle(list: { any }, x: number): number
	for i = #list, 2, -1 do
		x = Rng.next(x)
		local j = x % i + 1
		list[i], list[j] = list[j], list[i]
	end
	return x
end

return Rng
