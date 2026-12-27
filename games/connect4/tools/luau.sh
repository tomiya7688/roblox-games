#!/usr/bin/env bash
# 公式の luau CLI で実行する（なければ .bin/ に取ってくる。版とハッシュは固定）。
# 使い方: tools/luau.sh ファイル.luau [-a 引数...]
set -euo pipefail
version=0.751
sha=5078ded062b0fbc9a9250974b4bcaa6cd10886c24ca4cefa75ef6ab6bd4af1e9
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$root/.bin/luau-$version"
if [ ! -x "$bin" ]; then
	tmp="$(mktemp -d)"
	trap 'rm -rf "$tmp"' EXIT
	curl -fsSL -o "$tmp/luau.zip" "https://github.com/luau-lang/luau/releases/download/$version/luau-ubuntu.zip"
	echo "$sha  $tmp/luau.zip" | sha256sum -c --quiet
	unzip -q "$tmp/luau.zip" luau luau-analyze -d "$tmp"
	mkdir -p "$root/.bin"
	mv "$tmp/luau-analyze" "$root/.bin/luau-analyze-$version"
	mv "$tmp/luau" "$bin"
	trap - EXIT
	rm -rf "$tmp"
fi
exec "$bin" -O2 --codegen "$@"
