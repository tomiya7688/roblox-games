# 公式の luau CLI (Windows) で実行する。なければ games/connect4/.bin/ に取得する。
# 使い方: ./tools/luau.ps1 ファイル.luau [-a 引数...]
$ErrorActionPreference = "Stop"
$version = "0.751"
$root = Split-Path -Parent $PSScriptRoot
$binDir = Join-Path $root ".bin"
$exe = Join-Path $binDir "luau-$version.exe"
$analyzeExe = Join-Path $binDir "luau-analyze-$version.exe"

if (-not (Test-Path $exe)) {
	$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("luau-dl-" + [System.Guid]::NewGuid().ToString("N"))
	New-Item -ItemType Directory -Path $tmp | Out-Null
	try {
		$zip = Join-Path $tmp "luau-windows.zip"
		$url = "https://github.com/luau-lang/luau/releases/download/$version/luau-windows.zip"
		Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
		Expand-Archive -Path $zip -DestinationPath $tmp -Force
		New-Item -ItemType Directory -Path $binDir -Force | Out-Null
		Move-Item -Path (Join-Path $tmp "luau.exe") -Destination $exe -Force
		if (Test-Path (Join-Path $tmp "luau-analyze.exe")) {
			Move-Item -Path (Join-Path $tmp "luau-analyze.exe") -Destination $analyzeExe -Force
		}
	} finally {
		if (Test-Path $tmp) {
			Remove-Item -Path $tmp -Recurse -Force
		}
	}
}

& $exe -O2 --codegen @args
exit $LASTEXITCODE
