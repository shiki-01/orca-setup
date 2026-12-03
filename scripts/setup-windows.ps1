# Windows 側のセットアップ補助
# 内容: Orca の導入確認、SSH 鍵の用意（SSH ホスト方式用）
# Orca 本体のインストールと GUI 設定は対話操作のため、このスクリプトでは確認と案内のみ行う。

$ErrorActionPreference = "Stop"

# 1. Orca の導入確認
$orca = Get-Command orca -ErrorAction SilentlyContinue
$orcaApp = Test-Path "$env:LOCALAPPDATA\Programs\Orca"
if ($orca -or $orcaApp) {
    Write-Host "[orca] 導入済みのようです"
} else {
    Write-Host "[orca] 未導入のため、公式ダウンロードページを開きます"
    Start-Process "https://onorca.dev/download"
    Write-Host "[orca] インストール後にこのスクリプトを再実行してください"
}

# 2. SSH 鍵の用意（WSL への SSH ホスト方式で使用）
$sshDir = Join-Path $env:USERPROFILE ".ssh"
$key = Join-Path $sshDir "id_ed25519"
if (Test-Path $key) {
    Write-Host "[ssh] 鍵は用意済みです ($key)"
} else {
    Write-Host "[ssh] ed25519 鍵を生成します"
    New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
    ssh-keygen -t ed25519 -f $key
    Write-Host "[ssh] 生成しました。次に WSL 側で setup-wsl.sh を実行すると公開鍵が登録されます"
}

# 3. 常駐方針の配置（Windows ネイティブで CLI を使う場合。WSL 側は setup-wsl.sh が配置する）
#    Claude には core + claude、agy には core + agy を配置する
$policyDir = Join-Path $PSScriptRoot "..\policy"
function Deploy-Policy($target, $parts) {
    $dir = Split-Path $target
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $existing = ""
    if (Test-Path $target) { $existing = Get-Content -Raw $target }
    $existing = [regex]::Replace($existing, "(?s)<!-- orca-policy:start -->.*?<!-- orca-policy:end -->\r?\n?", "")
    $body = ($parts | ForEach-Object { Get-Content -Raw (Join-Path $policyDir $_) }) -join "`n"
    $block = "<!-- orca-policy:start -->`n" + $body + "`n<!-- orca-policy:end -->`n"
    Set-Content -Path $target -Value ($existing.TrimEnd() + "`n" + $block) -Encoding UTF8
    Write-Host "[policy] 配置しました: $target"
}
if (Test-Path (Join-Path $policyDir "core.md")) {
    Deploy-Policy (Join-Path $env:USERPROFILE ".claude\CLAUDE.md") @("core.md", "claude.md")
    Deploy-Policy (Join-Path $env:USERPROFILE ".gemini\GEMINI.md") @("core.md", "agy.md")
}

Write-Host ""
Write-Host "残りの手順は手動で行ってください（docs/setup-windows.md 参照）。"
Write-Host "  1. WSL 側で scripts/setup-wsl.sh を実行する"
Write-Host "  2. Orca の Settings -> Agents -> Agent Permissions を Manual に変更する"
Write-Host "  3. 既定シェルを WSL に設定する（または SSH ホスト localhost:2222 を登録する）"
Write-Host "  4. Orca のリポジトリ設定に setup-session.sh の起点の1行を登録する"
