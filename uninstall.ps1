$ErrorActionPreference = "Stop"
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {
}

$packageRoot = $PSScriptRoot
$stateDir = Join-Path $packageRoot ".state"
$statePath = Join-Path $stateDir "install-state.json"

function Remove-EmptyDirectory {
    param([string]$Path)
    if ((Test-Path -LiteralPath $Path -PathType Container) -and
        (@(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue).Count -eq 0)) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    }
}

try {
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host "  三角初华祥子叫替换循环鱼雷警报mod 卸载器" -ForegroundColor Cyan
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host ""

    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) {
        Write-Host "没有找到安装记录。" -ForegroundColor Yellow
        Write-Host "可能已经卸载，或者不是通过这个文件夹里的 install.bat 安装的。"
        Write-Host "手动安装的用户：删除游戏 bin\<版本号>\res_mods\banks 下的 Ultra、High、Low 三个文件夹里的 content_ui_battle.bnk 即可。"
        exit 1
    }

    $state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "安装版本：bin\$($state.build)"
    foreach ($item in @($state.items)) {
        $target = [string]$item.target
        $roleLabel = "音效资源"
        if ([string]$item.role -eq "logic") {
            $roleLabel = "逻辑"
        }
        if ($item.hadOriginal -and $item.backup) {
            $backupFull = Join-Path $stateDir ([string]$item.backup)
            if (-not (Test-Path -LiteralPath $backupFull -PathType Leaf)) {
                throw "找不到原版备份，无法恢复：$backupFull"
            }
            Copy-Item -LiteralPath $backupFull -Destination $target -Force
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -ne
                (Get-FileHash -LiteralPath $backupFull -Algorithm SHA256).Hash.ToLowerInvariant()) {
                throw "恢复后的文件校验失败：$target"
            }
            Write-Host "[已恢复] $($item.quality) 音质${roleLabel}原版 bank" -ForegroundColor Green
        } else {
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                Remove-Item -LiteralPath $target -Force
            }
            Write-Host "[已移除] $($item.quality) 音质${roleLabel}模组 bank" -ForegroundColor Green
        }
        Remove-EmptyDirectory -Path (Split-Path -Parent $target)
        Remove-EmptyDirectory -Path (Split-Path -Parent (Split-Path -Parent $target))
    }

    Remove-Item -LiteralPath $stateDir -Recurse -Force
    Write-Host ""
    Write-Host "卸载完成，游戏已恢复安装前的状态。" -ForegroundColor Green
    Write-Host "如果游戏正在运行，请先完全退出游戏再重新启动。"
    Write-Host ""
    exit 0
} catch {
    Write-Host ""
    Write-Host "卸载失败：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host "原版备份仍保留在 $(Join-Path $packageRoot '.state') 中，请先不要删除这个文件夹。"
    exit 1
}
