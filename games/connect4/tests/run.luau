-- 全テストを実行する。失敗があれば終了コード1。
-- tools/luau.sh tests/run.luau  または  lune run tests/run（どちらも games/connect4 から）
-- luau CLI はフォルダを読めないので、spec を足したらここに1行足す。
local lib = require("./lib")

require("./board.spec")
require("./effects.spec")
require("./engine.spec")
require("./items.spec")
require("./view.spec")
require("./validate.spec")
require("./fuzz.spec")
require("./ai.spec")
require("./sim.spec")
require("./legality.spec")
require("./match.spec")
require("./gacha.spec")
require("./profile.spec")
require("./tables.spec")

if lib.summary() > 0 then
	error("tests failed", 0)
end
