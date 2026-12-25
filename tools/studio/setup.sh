#!/bin/bash
# Ubuntu 24.04 のコンテナに Wine と Roblox Studio を入れて起動する。
# 使い方: tools/studio/setup.sh [作業ディレクトリ]   (root で実行。約1.2GB)
# 注意: 個々の手順は実行確認済みだが、このスクリプトを通しで実行した確認はまだ。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:-$HOME/studio}
if ! command -v wine >/dev/null; then
  mkdir -p /etc/apt/keyrings
  curl -fsSL https://dl.winehq.org/wine-builds/winehq.key -o /etc/apt/keyrings/winehq-archive.key
  curl -fsSL https://dl.winehq.org/wine-builds/ubuntu/dists/noble/winehq-noble.sources -o /etc/apt/sources.list.d/winehq-noble.sources
  dpkg --add-architecture i386
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --install-recommends winehq-staging mesa-vulkan-drivers vulkan-tools xvfb xdotool imagemagick
fi
mkdir -p "$WORK/dl"
VER=$(curl -fsS https://clientsettingscdn.roblox.com/v2/client-version/WindowsStudio64 | python3 -c 'import json,sys;print(json.load(sys.stdin)["clientVersionUpload"])')
curl -fsS "https://setup.rbxcdn.com/$VER-rbxPkgManifest.txt" -o "$WORK/manifest"
python3 -I "$HERE/fetch.py" "$WORK" "$VER"
export WINEPREFIX="$WORK/prefix" WINEDEBUG=err-all,fixme-all DISPLAY=:99 WINEDLLOVERRIDES="mscoree,mshtml="
pgrep -f 'Xvfb :99' >/dev/null || { Xvfb :99 -screen 0 1440x900x24 >"$WORK/xvfb.log" 2>&1 & sleep 2; }
wineboot -u
winecfg -v win10
cd "$WORK/app" && nohup wine RobloxStudioBeta.exe >"$WORK/studio.log" 2>&1 &
