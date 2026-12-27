#!/usr/bin/env bash
# 一番強いデッキ（10枚・コスト100以内・同じ札2枚まで）を、CPU同士の対戦で探す。4コアで並べる。
# 使い方: tools/optimize_deck.sh search [分=18] [種=1]     … 入れ替えながら探す。結果は build/opt/search.json
#         tools/optimize_deck.sh sweep                      … 探索の一番の1枚入れ替えを全部試す。build/opt/search2.json
#         tools/optimize_deck.sh final                      … 上位を新しい種で測り直す。build/opt/final.json
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/build/opt"
exec python3 "$root/tools/optimize_deck.py" "$root" "$@"
