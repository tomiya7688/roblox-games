-- tests/*.spec.luau を全部読み込んで実行する。失敗があれば終了コード1。
-- 実行はリポジトリのルートから: lune run tests/run
local fs = require("@lune/fs")
local process = require("@lune/process")
local lib = require("./lib")

local names = fs.readDir("tests")
table.sort(names)

for _, name in names do
	local base = string.match(name, "^(.+%.spec)%.luau$")
	if base then
		require("./" .. base)
	end
end

local failed = lib.summary()
if failed > 0 then
	process.exit(1)
end
