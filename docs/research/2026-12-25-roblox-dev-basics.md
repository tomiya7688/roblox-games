# ロブロックスのゲームの作り方（調査メモ 2026-12-25）

## 全体像
- **Roblox Studio**（無料の制作ソフト）でゲームを作り、Robloxに公開する。
- Studioは **Windows / Mac専用**（Linuxは対象外）。最低 Windows 10 / macOS 10.14、推奨 Windows 11 / macOS 14以上。
- 言語は **Luau**（Lua 5.1派生）。
- 用語: Experience＝ゲーム全体、Place＝その中の1ステージ/ロビー。

## プログラムの基本構造
| 置き場所 | 種類 | 役割 |
|---|---|---|
| ServerScriptService | Script | サーバー。ルール、判定、セーブ |
| StarterPlayerScripts / StarterGui | LocalScript | 各プレイヤー側。画面、入力 |
| ReplicatedStorage | ModuleScript / RemoteEvent | 両方で使う部品と通信口 |

- **重要な原則: 判定はサーバーで行う。** クライアントからの通信は改ざんできるので、サーバーで必ず検証する。
- セーブは **DataStoreService**（サーバーのみ）。`UpdateAsync`を使い、`pcall`で失敗に備え、セッションロックで二重書き込みを防ぐ。

## 制作の流れ
1. Studioを入れて新規Placeを作る
2. 地形・モデル・UIを置き、スクリプトを書く
3. Studioでテストプレイ（複数人テストも可能）
4. File > Publish で保存し、公開設定を行う

## コードをファイルで管理する方法（AI/サブエージェント向き）
- **Rojo**: PC上のファイルをStudioに同期する。`rojo serve`（同期）、`rojo build -o build.rbxl`（Placeファイル生成）。Linux版バイナリもある（このクラウド環境でのビルドは未検証）。
- **Rokit**（ツールのバージョン管理）、**Wally**（パッケージ）、**Selene**（lint）、**StyLua**（整形）。
- **Lune**: Studioなしで Luau を実行できる。ルール判定などの純粋なロジックはこれで自動テストできる。
- Studioの画面・物理・通信の確認はStudioが必要。

## Studio内蔵のMCPサーバー
- Studioの Assistant > … > Manage MCP Servers で「Enable Studio as MCP server」をオン。Claude CodeはQuick connectで接続できる。
- できること: スクリプトの読み書き、Luau実行、プレイテストの開始停止、コンソール出力の取得、画面キャプチャ、入力操作など。
- StudioのあるPC上で動くローカルサーバーなので、このクラウド環境からは直接つながらない。

## 公開の条件
- 初期状態は自分と編集権限のある人だけが遊べる。
- **16歳以上＋信頼できる友達に公開**: アカウント作成2日以上、年齢確認（顔推定かID）、コンテンツ質問への回答。
- **全年齢（子ども向け含む）に公開**: 上記に加えて、18歳以上は政府発行ID（18歳未満は顔推定）、2段階認証、Roblox Plus/Premium 2か月連続加入 または 返金対象の1,000 Robux（ゲームごと）、60日以内に年齢確認済みの熱心なプレイヤー100人のプレイ、コンテンツ質問票で Minimal/Mild/Moderate 評価。
- 1,000 Robuxの返金条件は公式ページ間で記述が異なるため、支払う前に要確認。

## 参考
- https://create.roblox.com/docs/tutorials/first-experience
- https://create.roblox.com/docs/studio/setup
- https://create.roblox.com/docs/studio/mcp
- https://create.roblox.com/docs/scripting/security/client-server-boundary
- https://create.roblox.com/docs/cloud-services/data-stores/best-practices
- https://create.roblox.com/docs/production/publishing/publish-games-and-places
- https://create.roblox.com/docs/production/publishing/kids-and-select
- https://rojo.space/docs/v7/getting-started/installation/
