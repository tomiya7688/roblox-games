#!/usr/bin/env bash
# バランス調整用の自動対戦を、CPUの数だけ並べて動かし、まとめる。
# 使い方: tools/sim.sh [--pairs 組数=2000] [--starter 組数=pairs/10] [--seed 1] [--jobs コア数]
#                      [--ai auto|random] [--depth N] [--samples N] [--beam N] [--out 出力先=build/sim/latest]
# 1組 = 席を入れ替えた2局。出力: <out>/report.md, <out>/result.json
# 毎回新しい <out>/run.XXXXXX に src/ と tools/ を写して使うので、実行中にファイルが変わっても混ざらない。
# 古い run.* は自動では消さない。
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
pairs=2000 starter="" seed=1 jobs="$(nproc)" out="$root/build/sim/latest"
extra=()
while [ $# -gt 0 ]; do
	[ $# -ge 2 ] || { echo "値がありません: $1" >&2; exit 1; }
	case "$1" in
	--pairs) pairs="$2" ;;
	--starter) starter="$2" ;;
	--seed) seed="$2" ;;
	--jobs) jobs="$2" ;;
	--out) out="$2" ;;
	--ai | --depth | --samples | --beam) extra+=("${1#--}=$2") ;;
	*) echo "不明な引数: $1" >&2; exit 1 ;;
	esac
	shift 2
done
starter="${starter:-$((pairs / 10))}"

mkdir -p "$out"
out="$(cd "$out" && pwd)"
run="$(mktemp -d "$out/run.XXXXXX")"
mkdir -p "$run/snap" "$run/parts"
cp -r "$root/src" "$root/tools" "$run/snap/"

# 進み具合が分かり、1つ失敗しても残りが使えるように、コア数より細かく分ける
shards=$((jobs * 8))
export RUN="$run" LUAU="$root/tools/luau.sh" PAIRS="$pairs" STARTER="$starter" SEED="$seed" SHARDS="$shards" EXTRA="${extra[*]-}"
echo 'return 0' >"$run/warmup.luau"
"$LUAU" "$run/warmup.luau" # 並列で同時に取りに行かないよう、先に用意する
start=$(date +%s)
seq 0 $((shards - 1)) | xargs -P "$jobs" -I{} bash -c '
	f="$RUN/parts/p$1.luau"
	if {
		echo "return [==["
		"$LUAU" "$RUN/snap/tools/sim.luau" -a pairs="$PAIRS" starter="$STARTER" seed="$SEED" shard="$1" shards="$SHARDS" $EXTRA &&
			echo "]==]"
	} >"$f"; then
		echo "  分割 $(($1 + 1))/$SHARDS 完了" >&2
	else
		echo "分割 $1 が失敗:" >&2
		tail -n 5 "$f" >&2
		mv "$f" "$f.failed"
	fi
' _ {}

args=()
missing=0
for ((i = 0; i < shards; i++)); do
	if [ -f "$run/parts/p$i.luau" ]; then args+=("part=$i"); else missing=$((missing + 1)); fi
done
[ ${#args[@]} -gt 0 ] || { echo "全部の分割が失敗しました" >&2; exit 1; }
"$LUAU" "$run/snap/tools/simreport.luau" -a pairs="$pairs" starter="$starter" seed="$seed" missing="$missing" "${args[@]}" >"$run/raw.txt" ||
	{ tail -n 20 "$run/raw.txt" >&2; exit 1; }
awk -v j="$out/result.json" -v m="$out/report.md" '
	$0 == "@@JSON" { f = j; next }
	$0 == "@@MD" { f = m; next }
	f { print > f }
' "$run/raw.txt"
echo "完了 $(($(date +%s) - start))秒: $out/report.md  $out/result.json" >&2
[ "$missing" -eq 0 ]
