#!/bin/bash
# build/game.rbxl を Open Cloud で既存の Place に公開する。
# 使い方: PLACE_ID=<数字> tools/publish.sh
# API キーはここに書かない。環境のネットワークシークレットが apis.roblox.com への
# 通信に x-api-key ヘッダーを付ける。キーには対象ゲームの universe:publish 権限が要る。
# そのキーは必ずユーザー所有（個人のアカウントで作ったもの）にする。グループ所有のキーには
# この公開の権限を付けられない。
# エンドポイントは公式リファレンス (creator-docs: cloud/guides/usage-place-publishing) による。
# この方式では universeId は URL に要らない。
set -euo pipefail
: "${PLACE_ID:?PLACE_ID を指定してください}"
[[ $PLACE_ID =~ ^[0-9]+$ ]] || { echo "PLACE_ID は数字です" >&2; exit 1; }
cd "$(dirname "$0")/.."

rojo build -o build/game.rbxl

curl --fail-with-body -sS --request PATCH "https://apis.roblox.com/assets/v1/assets/${PLACE_ID}" \
  --form "request={\"assetId\": ${PLACE_ID}, \"assetType\": \"Place\", \"published\": true}" \
  --form "fileContent=@build/game.rbxl;type=application/octet-stream"
echo
# 公開は非同期。返った operations/{id} を done=true になるまで確認する:
#   curl https://apis.roblox.com/assets/v1/operations/{id}
