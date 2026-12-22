[CmdletBinding()]
param(
    [string]$GamePath = "",
    [switch]$AllowUntestedBuild
)

$ErrorActionPreference = "Stop"
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {
}

$packageRoot = $PSScriptRoot
$manifestPath = Join-Path $packageRoot "manifest.json"
$stateDir = Join-Path $packageRoot ".state"
$statePath = Join-Path $stateDir "install-state.json"

function Get-AlarmModSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-LatestBuild {
    param([string]$Root)
    $binDir = Join-Path $Root "bin"
    if (-not (Test-Path -LiteralPath $binDir -PathType Container)) {
        return $null
    }
    $builds = @(Get-ChildItem -LiteralPath $binDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+$' } |
        Sort-Object @{ Expression = { [long]$_.Name }; Descending = $true })
    foreach ($build in $builds) {
        if (Test-Path -LiteralPath (Join-Path $build.FullName "bin64") -PathType Container) {
            return $build
        }
    }
    return $null
}

function Get-GameCandidates {
    $found = New-Object System.Collections.Generic.List[string]
    $add = {
        param([string]$Candidate)
        if ([string]::IsNullOrWhiteSpace($Candidate)) {
            return
        }
        $clean = $Candidate.Trim().Trim('"')
        try {
            $full = [System.IO.Path]::GetFullPath($clean)
        } catch {
            return
        }
        if ((Test-Path -LiteralPath $full -PathType Container) -and (-not $found.Contains($full))) {
            [void]$found.Add($full)
        }
    }

    $uninstallPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($key in $uninstallPaths) {
        Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match '^World.of.Warships' -and $_.InstallLocation } |
            ForEach-Object { & $add ([string]$_.InstallLocation) }
    }

    $steamPath = ""
    try {
        $steamPath = [string](Get-ItemProperty -LiteralPath "HKCU:\Software\Valve\Steam" -ErrorAction Stop).SteamPath
    } catch {
    }
    if ($steamPath) {
        $steamPath = $steamPath.Replace("/", "\")
        & $add (Join-Path $steamPath "steamapps\common\World of Warships")
        $vdf = Join-Path $steamPath "steamapps\libraryfolders.vdf"
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            $vdfText = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
            foreach ($match in [regex]::Matches($vdfText, '"path"\s+"([^"]+)"')) {
                $library = $match.Groups[1].Value.Replace("\\", "\")
                & $add (Join-Path $library "steamapps\common\World of Warships")
            }
        }
    }

    foreach ($drive in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $root = $drive.Root
        if (-not $root) { continue }
        & $add (Join-Path $root "SteamLibrary\steamapps\common\World of Warships")
        & $add (Join-Path $root "Steam\steamapps\common\World of Warships")
        & $add (Join-Path $root "Program Files (x86)\Steam\steamapps\common\World of Warships")
        & $add (Join-Path $root "Program Files\Steam\steamapps\common\World of Warships")
        & $add (Join-Path $root "Games\WG\World_of_Warships_PT")
        & $add (Join-Path $root "Games\WG\World_of_Warships")
        & $add (Join-Path $root "Games\World_of_Warships")
    }
    return $found
}

function Get-ClientKind {
    param([string]$Root)
    if ((Test-Path -LiteralPath (Join-Path $Root "wgc_api.exe") -PathType Leaf) -or
        (Test-Path -LiteralPath (Join-Path $Root "game_info.xml") -PathType Leaf)) {
        return "WGC"
    }
    if ((Test-Path -LiteralPath (Join-Path $Root "steam_api64.dll") -PathType Leaf) -or
        ($Root -match '(?i)steamapps')) {
        return "Steam"
    }
    return "未知"
}

try {
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host "  三角初华祥子叫替换循环鱼雷警报mod 安装器" -ForegroundColor Cyan
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host "  本模组由 AI 生成和修改 · 非官方作品 · 使用风险自担" -ForegroundColor Yellow
    Write-Host ""

    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "找不到 manifest.json。请先将整个压缩包完整解压到普通文件夹，再运行安装器。"
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $testedBuild = [string]$manifest.testedClient.build
    $testedGameVersion = [string]$manifest.testedClient.gameVersion
    $detectRoots = @()
    if ($GamePath) {
        if (-not (Test-Path -LiteralPath $GamePath -PathType Container)) {
            throw "指定的游戏目录不存在：$GamePath"
        }
        $detectRoots = @((Resolve-Path -LiteralPath $GamePath).Path)
    } else {
        $detectRoots = @(Get-GameCandidates)
    }

    $clients = @()
    foreach ($root in $detectRoots) {
        $build = Get-LatestBuild -Root $root
        if ($null -eq $build) { continue }
        $clients += [pscustomobject]@{
            Root       = $root
            Build      = $build
            BuildNumber = [string]$build.Name
            Kind       = Get-ClientKind -Root $root
            Compatible = ([string]$build.Name -eq $testedBuild)
        }
    }
    if ($clients.Count -eq 0) {
        throw "没有自动找到《战舰世界》。请用 -GamePath 传入「游戏根目录」（其中应包含 bin 文件夹），例如：.\install.ps1 -GamePath '<游戏根目录>'"
    }

    Write-Host "检测到以下客户端："
    foreach ($client in $clients) {
        $stateText = "版本不匹配"
        if ($client.Compatible) { $stateText = "构建与本包匹配" }
        Write-Host ("  - {0} 版：{1}  [bin\{2}]  {3}" -f $client.Kind, $client.Root, $client.BuildNumber, $stateText)
    }
    Write-Host ""

    $supported = @($clients | Where-Object { $_.Compatible })
    $chosen = $null
    if ($supported.Count -gt 0) {
        $chosen = @($supported | Sort-Object @{ Expression = { if ($_.Kind -eq "Steam") { 0 } elseif ($_.Kind -eq "WGC") { 1 } else { 2 } } }, @{ Expression = { [long]$_.BuildNumber }; Descending = $true })[0]
    } elseif ($AllowUntestedBuild) {
        $chosen = @($clients | Sort-Object @{ Expression = { if ($_.Kind -eq "WGC") { 0 } elseif ($_.Kind -eq "Steam") { 1 } else { 2 } } }, @{ Expression = { [long]$_.BuildNumber }; Descending = $true })[0]
        Write-Host "警告：你使用了 -AllowUntestedBuild。本包只实测过 Steam $testedGameVersion / 构建 $testedBuild。" -ForegroundColor Yellow
        Write-Host "正在尝试未验证的客户端构建 $($chosen.BuildNumber)；不保证音频兼容或游戏稳定，请自行承担风险。" -ForegroundColor Yellow
        Write-Host ""
    } else {
        throw "本安装包只验证过《战舰世界》$testedGameVersion（构建 $testedBuild，Wwise bank 版本 $($manifest.testedClient.bankGeneratorVersion)）。当前检测到的客户端构建均不匹配，已停止安装，以免写入不兼容的 bank。`n请更新游戏，并等待模组适配新构建。WGC 用户请确认客户端为同一 $testedGameVersion.$testedBuild 构建。只有在确认资源版本一致并愿意自担风险时，才可通过 PowerShell 附加 -AllowUntestedBuild 参数强制尝试。"
    }
    $chosenRoot = [string]$chosen.Root
    $chosenBuild = $chosen.Build

    $resMods = Join-Path $chosenBuild.FullName "res_mods"
    $targetRoot = Join-Path $resMods "banks"
    Write-Host "选用客户端：$($chosen.Kind) 版"
    Write-Host "游戏根目录：$chosenRoot"
    Write-Host "目标版本：bin\$($chosenBuild.Name)  （bank 版本 $($manifest.testedClient.bankGeneratorVersion)）"
    if ($chosen.Compatible -and $chosen.Kind -eq "WGC") {
        Write-Host "已检测到与 Steam 实测版相同的构建号 $testedBuild。安装器支持 WGC 的目录结构，但尚未在 WGC 客户端完成实机验证。" -ForegroundColor Yellow
    }
    Write-Host "模组音质档位：Ultra / High / Low"
    Write-Host ""

    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        Write-Host "当前文件夹中已有安装记录。" -ForegroundColor Yellow
        Write-Host "请先双击 uninstall.bat 卸载旧版本，再重新运行 install.bat。" -ForegroundColor Yellow
        exit 1
    }

    foreach ($quality in @($manifest.qualities)) {
        foreach ($file in @($quality.files)) {
            $source = Join-Path $packageRoot ($file.path.Replace("/", "\"))
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
                throw "模组文件缺失：$source"
            }
            $actualHash = Get-AlarmModSha256 -Path $source
            if ($actualHash -ne $file.sha256) {
                throw "文件校验失败，压缩包可能损坏或不完整：$($file.path)"
            }
        }
    }

    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
    $installed = @()
    try {
        foreach ($quality in @($manifest.qualities)) {
            foreach ($file in @($quality.files)) {
                $source = Join-Path $packageRoot ($file.path.Replace("/", "\"))
                $relative = $file.path -replace '^banks/', '' -replace '/', '\'
                $target = Join-Path $targetRoot $relative
                $targetParent = Split-Path -Parent $target
                New-Item -ItemType Directory -Path $targetParent -Force | Out-Null

                $hadOriginal = $false
                $backupRelative = ""
                if (Test-Path -LiteralPath $target -PathType Leaf) {
                    if ((Get-AlarmModSha256 -Path $target) -ne $file.sha256) {
                        $hadOriginal = $true
                        $backupRelative = "backup\$relative"
                        $backupFull = Join-Path $stateDir $backupRelative
                        New-Item -ItemType Directory -Path (Split-Path -Parent $backupFull) -Force | Out-Null
                        Copy-Item -LiteralPath $target -Destination $backupFull -Force
                    }
                }

                Copy-Item -LiteralPath $source -Destination $target -Force
                if ((Get-AlarmModSha256 -Path $target) -ne $file.sha256) {
                    throw "安装后的文件校验失败：$target"
                }
                $installed += [ordered]@{
                    quality       = [string]$quality.quality
                    role          = [string]$file.role
                    target        = $target
                    hadOriginal   = $hadOriginal
                    backup         = $backupRelative
                    installedHash = $file.sha256
                }
            }
            Write-Host "[完成] $($quality.quality) · 音效资源与逻辑 bank 已写入" -ForegroundColor Green
        }

        $state = [ordered]@{
            modVersion  = [string]$manifest.version
            installedAt = (Get-Date).ToString("o")
            gameRoot    = $chosenRoot
            build       = [string]$chosenBuild.Name
            items       = @($installed)
        }
        $state | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $statePath -Encoding UTF8
    } catch {
        Write-Host "安装过程中出错，正在恢复..." -ForegroundColor Red
        foreach ($item in @($installed)) {
            if ($item.hadOriginal -and $item.backup) {
                $backupFull = Join-Path $stateDir $item.backup
                if (Test-Path -LiteralPath $backupFull) {
                    Copy-Item -LiteralPath $backupFull -Destination $item.target -Force
                }
            } elseif (Test-Path -LiteralPath $item.target) {
                Remove-Item -LiteralPath $item.target -Force -ErrorAction SilentlyContinue
            }
        }
        throw
    }

    Write-Host ""
    Write-Host "安装成功！" -ForegroundColor Green
    Write-Host "安装已完成。请先完全退出游戏（如正在运行），再重新启动。"
    Write-Host "进入战斗后，当敌方鱼雷触发鱼雷接近警报时，循环警报将播放本模组的人声净化版本。"
    Write-Host "如需恢复原版，请双击 uninstall.bat。"
    Write-Host ""
    exit 0
} catch {
    Write-Host ""
    Write-Host "安装失败：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host "如果安装失败，请确认游戏已完全退出且能够正常启动，然后重试；仍无法解决时，可右键 install.bat，选择「以管理员身份运行」。"
    exit 1
}
