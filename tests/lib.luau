-- 最小テストヘルパー。テストは実行時に即座に走り、結果を集計する。
local lib = {}

local passed = 0
local failed = 0

-- name のテストを fn で実行する。失敗は集計に積むだけで、例外は外に出さない。
function lib.test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

-- 数値は 1e-9 の誤差まで等しいとみなす。それ以外は == で比べる。
function lib.eq(actual: any, expected: any)
	local same
	if type(actual) == "number" and type(expected) == "number" then
		same = math.abs(actual - expected) <= 1e-9
	else
		same = actual == expected
	end
	if not same then
		error(`expected {tostring(expected)}, got {tostring(actual)}`, 2)
	end
end

-- 結果を表示し、失敗数を返す。
function lib.summary(): number
	print(`{passed} passed, {failed} failed`)
	return failed
end

return lib
