<#
.SYNOPSIS
    MiaoPic v3 洁净环境安装、启动、运行与卸载端到端回归验收脚本。
.DESCRIPTION
    1. 校验 MiaoPic-Setup-win-x64.exe 存在且体积 <= 45 MB。
    2. 在隔离临时目录执行静默完整安装（CRC32 校验 + 解压 + HKCU 卸载注册表，无需管理员权限）。
    3. 清空 QT_* / 开发环境变量并将 PATH 收敛为纯系统路径，运行已安装的 MiaoPic.exe --health-check --require-bundled-fonts：
       - 验证 Qt 6 Quick + QML（含 QtQuick.Shapes / Qt6Svg）+ RHI 正常加载（依赖隔离 qt.conf，不接触宿主机 Qt SDK）
       - 验证 Rust miaopic_ffi.dll 异步引擎正常心跳
       - 验证内置更纱黑体 UI 简体中文（Sarasa UI SC）自安装目录 assets/fonts/Sarasa UI/ 加载成功
    4. 校验 HKCU Uninstall 注册表项字段完整（DisplayVersion=1.1.0）。
    5. 运行 Uninstall MiaoPic.exe --silent-uninstall 卸载并验证注册表项与安装目录零残留。
#>
[CmdletBinding()]
param(
    [string]$SetupExe = "",
    [int]$MaxInstallerMb = 45,
    [switch]$SkipRegistry
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$V3Root = (Resolve-Path (Join-Path $ScriptDir "..")).Path
if ([string]::IsNullOrWhiteSpace($SetupExe)) {
    $SetupExe = Join-Path $V3Root "dist\MiaoPic-Setup-win-x64.exe"
}
if (-not (Test-Path $SetupExe)) {
    throw "未找到安装包：$SetupExe"
}

$setupBytes = (Get-Item $SetupExe).Length
$setupMb = [math]::Round($setupBytes / 1MB, 2)
Write-Host ("==> [1/5] 校验安装包体积: {0:N2} MB (上限 <= {1} MB)" -f $setupMb, $MaxInstallerMb) -ForegroundColor Cyan
if ($setupMb -gt $MaxInstallerMb) {
    throw "安装包体积 ${setupMb} MB 超过目标上限 ${MaxInstallerMb} MB"
}

# 使用与仓库隔离的临时安装目录（无任何父目录包含 v3/assets）
$sandboxRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("miaopic-v3-clean-verify-" + [System.Diagnostics.Process]::GetCurrentProcess().Id)
$installDir = Join-Path $sandboxRoot "MiaoPic"
$smokeDbDir = Join-Path $sandboxRoot "user-lib"
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MiaoPic"

if (Test-Path $sandboxRoot) {
    Remove-Item -Recurse -Force $sandboxRoot
}
New-Item -ItemType Directory -Force -Path $sandboxRoot | Out-Null

# 备份宿主可能已有的 HKCU 卸载项，验收结束后如原先不存在则确认被彻底删除
$hadRegBefore = Test-Path $regPath

try {
    Write-Host "==> [2/5] 免管理员权限静默安装至隔离目录: $installDir" -ForegroundColor Cyan
    $installFlag = if ($SkipRegistry) { "--silent-test" } else { "--silent-install" }
    $instProc = Start-Process -FilePath $SetupExe -ArgumentList @($installFlag, "`"$installDir`"") -Wait -PassThru
    if ($instProc.ExitCode -ne 0) {
        $errFile = if ($SkipRegistry) { "$installDir.test-err.txt" } else { "$installDir.install-err.txt" }
        $detail = if (Test-Path $errFile) { Get-Content $errFile -Raw -Encoding UTF8 } else { "无详细日志" }
        throw "静默安装失败 (exit=$($instProc.ExitCode)): $detail"
    }

    $installedExe = Join-Path $installDir "MiaoPic.exe"
    $uninstallerExe = Join-Path $installDir "Uninstall MiaoPic.exe"
    $mcpExe = Join-Path $installDir "miaopic-mcp.exe"
    $aiWorkerExe = Join-Path $installDir "miaopic-ai-worker.exe"
    $browserExtManifest = Join-Path $installDir "extensions\browser-capture\manifest.json"
    $shapesQmldir = Join-Path $installDir "qml\QtQuick\Shapes\qmldir"
    $shapesPlugin = Join-Path $installDir "qml\QtQuick\Shapes\qmlshapesplugin.dll"
    $qsvgPlugin = Join-Path $installDir "imageformats\qsvg.dll"
    $qt6SvgDll = Join-Path $installDir "Qt6Svg.dll"
    $qtConf = Join-Path $installDir "qt.conf"
    $licenseFile = Join-Path $installDir "LICENSE"
    $copyingFile = Join-Path $installDir "COPYING"
    $noticesFile = Join-Path $installDir "THIRD_PARTY_NOTICES.md"

    foreach ($f in @($installedExe, $uninstallerExe, $mcpExe, $aiWorkerExe, $browserExtManifest, $shapesQmldir, $shapesPlugin, $qsvgPlugin, $qt6SvgDll, $qtConf, $licenseFile, $copyingFile, $noticesFile)) {
        if (-not (Test-Path -LiteralPath $f)) {
            throw "安装目录缺少必需文件：$f"
        }
    }
    $retiredSidecar = Join-Path $installDir "miaopic-plugin-sidecar.exe"
    $retiredExifPlugin = Join-Path $installDir "plugins-official\miaopic.exif-ai-inspector\manifest.json"
    foreach ($rf in @($retiredSidecar, $retiredExifPlugin)) {
        if (Test-Path -LiteralPath $rf) {
            throw "安装目录残留已退役旧插件文件：$rf"
        }
    }
    foreach ($thinExe in @($mcpExe, $aiWorkerExe)) {
        $thinSize = (Get-Item -LiteralPath $thinExe).Length
        if ($thinSize -ge 1MB) {
            throw ("薄启动器体积异常（应 < 1 MB，防止重复静态链接 miaopic-core）：{0} = {1:N2} MB" -f $thinExe, ($thinSize / 1MB))
        }
    }
    $redundantIco = Join-Path $installDir "assets\icons\miaopic.ico"
    if (Test-Path -LiteralPath $redundantIco) {
        throw "安装目录存在冗余磁盘图标文件（已嵌入 PE/QRC）：$redundantIco"
    }
    $forbiddenStageFiles = @("WindowsCodecs.dll", "gswin64c.exe", "gsdll64.dll", "miaopic_codec_reference.dll", "qjpeg.dll", "qgif.dll", "qwebp.dll", "qtiff.dll", "qtga.dll", "qwbmp.dll", "qicns.dll", "qico.dll")
    Get-ChildItem -Path $installDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
        if ($forbiddenStageFiles -contains $_.Name -or $_.Name -match '(?i)^(GRACoL|ISOcoated|RSWOP|JapanColor|USWebCoated|CoatedFOGRA).*\.(icc|icm)$') {
            throw "安装目录发现违禁或未裁剪文件：$($_.FullName)"
        }
    }
    foreach ($sarasaFile in @("SarasaUiSC-Regular.ttf", "SarasaUiSC-SemiBold.ttf")) {
        $sarasaPath = Join-Path $installDir "assets\fonts\Sarasa UI\$sarasaFile"
        if (-not (Test-Path -LiteralPath $sarasaPath)) {
            throw "安装目录缺少内置 Sarasa UI SC 字体：$sarasaPath"
        }
    }

    Write-Host "==> [3/5] 校验 HKCU 卸载注册表项（免管理员权限）" -ForegroundColor Cyan
    if ($SkipRegistry) {
        Write-Host "  已指定 -SkipRegistry（跳过受限沙箱 HKCU 注册表读写检查）" -ForegroundColor Yellow
    } else {
        if (-not (Test-Path $regPath)) {
            throw "未写入 HKCU 卸载注册表项：$regPath"
        }
        $regProps = Get-ItemProperty -Path $regPath
        if ($regProps.DisplayName -ne "MiaoPic" -or $regProps.DisplayVersion -ne "1.1.0") {
            throw "卸载注册表信息异常：DisplayName=$($regProps.DisplayName), DisplayVersion=$($regProps.DisplayVersion)"
        }
        if ($regProps.InstallLocation -ne $installDir) {
            throw "卸载注册表 InstallLocation 不匹配：$($regProps.InstallLocation)"
        }
        Write-Host ("  注册表校验通过: DisplayName={0}, Version={1}, EstimatedSize={2} KB" -f $regProps.DisplayName, $regProps.DisplayVersion, $regProps.EstimatedSize)
    }

    Write-Host "==> [4/5] 洁净环境变量下启动已安装 MiaoPic.exe --health-check --require-bundled-fonts" -ForegroundColor Cyan
    $outLog = Join-Path $sandboxRoot "smoke-stdout.log"
    $errLog = Join-Path $sandboxRoot "smoke-stderr.log"

    # 剥离全部开发环境变量与宿主机 Qt SDK 路径，仅保留 Windows 基础系统目录（直接使用随包 qwindows.dll + D3D11）
    $savedEnv = @{}
    foreach ($k in @("PATH", "QT_ROOT", "QT_PLUGIN_PATH", "QML_IMPORT_PATH", "QML2_IMPORT_PATH", "QT_QPA_PLATFORM", "MIAOPIC_LIBRARY_DB", "MIAOPIC_FONTS_DIR", "MIAOPIC_FIXTURES_DIR", "QT_FORCE_STDERR_LOGGING")) {
        $savedEnv[$k] = [Environment]::GetEnvironmentVariable($k, "Process")
    }
    try {
        $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
        foreach ($rmKey in @("QT_ROOT", "QT_PLUGIN_PATH", "QML_IMPORT_PATH", "QML2_IMPORT_PATH", "QT_QPA_PLATFORM", "MIAOPIC_FONTS_DIR", "MIAOPIC_FIXTURES_DIR")) {
            Remove-Item "Env:$rmKey" -ErrorAction SilentlyContinue
        }
        $env:MIAOPIC_LIBRARY_DB = (Join-Path $smokeDbDir "library.db")
        $env:QT_FORCE_STDERR_LOGGING = "1"

        # 校验轻量化 miaopic-ai-worker.exe 在洁净环境下可动态加载 miaopic_ffi.dll 并响应 health / shutdown
        $workerPsi = New-Object System.Diagnostics.ProcessStartInfo
        $workerPsi.FileName = $aiWorkerExe
        $workerPsi.Arguments = "--idle-secs 15"
        $workerPsi.WorkingDirectory = $installDir
        $workerPsi.UseShellExecute = $false
        $workerPsi.CreateNoWindow = $true
        $workerPsi.RedirectStandardInput = $true
        $workerPsi.RedirectStandardOutput = $true
        $workerPsi.RedirectStandardError = $true
        $workerProc = [System.Diagnostics.Process]::Start($workerPsi)
        $workerProc.StandardInput.WriteLine('{"id":1,"method":"health","params":{}}')
        $workerProc.StandardInput.WriteLine('{"id":2,"method":"shutdown","params":{}}')
        $workerProc.StandardInput.Flush()
        $workerProc.StandardInput.Close()
        if (-not $workerProc.WaitForExit(10000)) {
            try { $workerProc.Kill() } catch {}
            throw "洁净环境 miaopic-ai-worker.exe 烟测超时（>10s）！"
        }
        $workerOut = $workerProc.StandardOutput.ReadToEnd()
        $workerErr = $workerProc.StandardError.ReadToEnd()
        if ($workerProc.ExitCode -ne 0 -or $workerOut -notmatch '"ok":true' -or $workerOut -notmatch '"bye":true') {
            throw "洁净环境 miaopic-ai-worker.exe 烟测失败 (exit=$($workerProc.ExitCode)): stdout=$workerOut stderr=$workerErr"
        }
        Write-Host "  miaopic-ai-worker.exe 薄启动器洁净加载 miaopic_ffi.dll 验证通过！"

        $appProc = Start-Process `
            -FilePath $installedExe `
            -ArgumentList @("--health-check", "--require-bundled-fonts") `
            -WorkingDirectory $installDir `
            -PassThru `
            -RedirectStandardOutput $outLog `
            -RedirectStandardError $errLog
        # PowerShell 5.1 需在 WaitForExit 前访问一次 Handle 才能可靠读取 ExitCode
        $null = $appProc.Handle
        if (-not $appProc.WaitForExit(15000)) {
            try { $appProc.Kill() } catch {}
            throw "洁净环境烟测超时（>15s）！"
        }
        $appProc.Refresh()
    } finally {
        foreach ($k in $savedEnv.Keys) {
            if ($null -eq $savedEnv[$k]) {
                Remove-Item "Env:$k" -ErrorAction SilentlyContinue
            } else {
                [Environment]::SetEnvironmentVariable($k, $savedEnv[$k], "Process")
            }
        }
    }

    $stdout = if (Test-Path $outLog) { Get-Content $outLog -Raw -ErrorAction SilentlyContinue } else { "" }
    $stderr = if (Test-Path $errLog) { Get-Content $errLog -Raw -ErrorAction SilentlyContinue } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($stdout)) { Write-Host $stdout.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($stderr)) { Write-Host $stderr.Trim() }
    if ($appProc.ExitCode -ne 0) {
        throw "洁净环境烟测失败（退出码 $($appProc.ExitCode)）！"
    }
    if ($stderr -notmatch "bundledFont=1" -and $stdout -notmatch "bundledFont=1") {
        throw "洁净环境烟测未确认加载随包 Sarasa UI SC 字体（bundledFont=1）！"
    }
    New-Item -ItemType Directory -Force -Path $smokeDbDir | Out-Null
    $userSentinel = Join-Path $smokeDbDir "user-library-sentinel.txt"
    Set-Content -Path $userSentinel -Value "keep-user-data" -Encoding UTF8
    Write-Host "  洁净环境启动、Rust 引擎心跳、QML 渲染与 Sarasa UI SC 字体加载全部通过！"

    Write-Host "==> [5/5] 执行卸载并校验零残留（保留用户素材库）" -ForegroundColor Cyan
    $uninstProc = Start-Process -FilePath $uninstallerExe -ArgumentList @("--silent-uninstall", "`"$installDir`"") -Wait -PassThru
    if ($uninstProc.ExitCode -ne 0) {
        $uErrFile = "$installDir.uninstall-err.txt"
        $uDetail = if (Test-Path $uErrFile) { Get-Content $uErrFile -Raw -Encoding UTF8 } else { "无详细日志" }
        throw "静默卸载失败（退出码 $($uninstProc.ExitCode)）：$uDetail"
    }

    # 等待延迟自清理 cmd.exe 完成目录移除（最多 8 秒）
    $deadline = (Get-Date).AddSeconds(8)
    while ((Test-Path $installDir) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 300
    }
    if (Test-Path $installDir) {
        $leftovers = (Get-ChildItem $installDir -Recurse | Select-Object -ExpandProperty FullName) -join "; "
        throw "卸载后安装目录仍有残留：$leftovers"
    }
    if (-not $SkipRegistry -and (Test-Path $regPath)) {
        throw "卸载后 HKCU 卸载注册表项未清理：$regPath"
    }
    if (-not (Test-Path $userSentinel)) {
        throw "卸载误删了独立用户素材库！"
    }
    Write-Host "  卸载验证通过：安装目录与 HKCU 注册表项零残留，用户素材库完整保留！" -ForegroundColor Green
} finally {
    if (Test-Path $sandboxRoot) {
        Remove-Item -Recurse -Force $sandboxRoot -ErrorAction SilentlyContinue
    }
    if (-not $hadRegBefore -and (Test-Path $regPath)) {
        Remove-Item -Recurse -Force $regPath -ErrorAction SilentlyContinue
    }
}
