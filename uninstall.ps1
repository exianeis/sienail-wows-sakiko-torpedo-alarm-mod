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
        Write-Host "可能已经卸载，或当初不是通过这个文件夹里的 install.bat 安装的。"
        Write-Host "如果是手动安装：请删除游戏 bin\<版本号>\res_mods\banks 下 Ultra、High、Low 三个文件夹中的 content_ui_battle.bnk 和 logic_ui_battle.bnk。"
        exit 1
    }

    $state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "目标版本：bin\$($state.build)"
    if (-not $state.gameRoot -or -not $state.build -or @($state.items).Count -eq 0) {
        throw "安装记录不完整，无法确认卸载范围，已停止操作。"
    }
    $allowedNames = @("content_ui_battle.bnk", "logic_ui_battle.bnk")
    $allowedQualities = @("Ultra", "High", "Low")
    $banksRoot = [System.IO.Path]::GetFullPath((Join-Path ([string]$state.gameRoot) ("bin\$($state.build)\res_mods\banks")))
    $banksPrefix = $banksRoot.TrimEnd("\") + "\"
    $statePrefix = [System.IO.Path]::GetFullPath($stateDir).TrimEnd("\") + "\"

    # 先完整校验安装记录与当前文件状态；任何冲突都在修改前中止。
    foreach ($item in @($state.items)) {
        $targetFull = [System.IO.Path]::GetFullPath([string]$item.target)
        $targetName = [System.IO.Path]::GetFileName($targetFull)
        $qualityName = [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($targetFull))
        if (-not $targetFull.StartsWith($banksPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
            $targetName -notin $allowedNames -or $qualityName -notin $allowedQualities) {
            throw "安装记录中的目标路径超出本模组六个 bank 的允许范围，已拒绝操作：$targetFull"
        }
        if ($item.hadOriginal -and $item.backup) {
            $backupFull = [System.IO.Path]::GetFullPath((Join-Path $stateDir ([string]$item.backup)))
            if (-not $backupFull.StartsWith($statePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "安装记录中的备份路径无效，已拒绝操作：$backupFull"
            }
            if (-not (Test-Path -LiteralPath $backupFull -PathType Leaf)) {
                throw "找不到原版备份，无法恢复：$backupFull"
            }
        }
        if (Test-Path -LiteralPath $targetFull -PathType Leaf) {
            $currentHash = (Get-FileHash -LiteralPath $targetFull -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($currentHash -ne ([string]$item.installedHash).ToLowerInvariant()) {
                throw "检测到文件冲突：$targetFull 的内容在本模组安装后被其它模组或人工修改。为保护现有内容，本次卸载未修改任何文件，并保留了安装记录。请先确认该文件的来源，将其恢复为本模组安装后的版本，再重新运行 uninstall.bat。"
            }
        }
    }

    foreach ($item in @($state.items)) {
        $target = [string]$item.target
        $roleLabel = "音效资源"
        if ([string]$item.role -eq "logic") {
            $roleLabel = "逻辑"
        }
        if ($item.hadOriginal -and $item.backup) {
            $backupFull = Join-Path $stateDir ([string]$item.backup)
            Copy-Item -LiteralPath $backupFull -Destination $target -Force
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -ne
                (Get-FileHash -LiteralPath $backupFull -Algorithm SHA256).Hash.ToLowerInvariant()) {
                throw "恢复后的文件校验失败：$target"
            }
            Write-Host "[已恢复] $($item.quality) · $roleLabel 原版 bank" -ForegroundColor Green
        } else {
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                Remove-Item -LiteralPath $target -Force
            }
            Write-Host "[已移除] $($item.quality) · $roleLabel 模组 bank" -ForegroundColor Green
        }
        Remove-EmptyDirectory -Path (Split-Path -Parent $target)
        Remove-EmptyDirectory -Path (Split-Path -Parent (Split-Path -Parent $target))
    }

    Remove-Item -LiteralPath $stateDir -Recurse -Force
    Write-Host ""
    Write-Host "卸载完成，游戏已恢复安装前的状态。" -ForegroundColor Green
    Write-Host "如游戏正在运行，请先完全退出后重新启动。"
    Write-Host ""
    exit 0
} catch {
    Write-Host ""
    Write-Host "卸载失败：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host "安装记录及原版备份仍保存在 $(Join-Path $packageRoot '.state') 中，请勿删除，以便排查后重试。"
    exit 1
}
