#requires -Version 5.1
<#
  Yinglong: the only build/packaging script.

  Builds everything from source and produces dist\Yinglong (+ zip):
    1. Eden engine + host DLL + pak tool + launcher (one CMake build)
    2. Flutter frontend
    3. pak assembly, verification and zip

  Usage:
    powershell -ExecutionPolicy Bypass -File build.ps1
    powershell -ExecutionPolicy Bypass -File build.ps1 -Version 1.0.10
    powershell -ExecutionPolicy Bypass -File build.ps1 -Release
#>
[CmdletBinding()]
param(
    [string]$Version = '1.0.10',
    [switch]$SkipFlutter,
    [switch]$NoZip,
    [switch]$Release,
    [int]$Jobs = 0
)

$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$edenSource = Join-Path $root '1-eden'
$frontendRoot = Join-Path $root '2-frontend'
$buildDir = Join-Path $root 'build-eden-vs2026'
if (-not (Test-Path (Join-Path $buildDir 'CMakeCache.txt'))) {
    $buildDir = Join-Path $root 'build'
}
$distDir = Join-Path $frontendRoot 'dist\Yinglong'
$stageDir = Join-Path $root '.build\pak'

$vcvars = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$flutter = 'D:\flutter\bin\flutter.bat'
$backupRelease = (Get-ChildItem 'D:\github_code\code\cc++\porject\switch-emultor-development_tool\Eden-backup' -Directory | Select-Object -First 1).FullName

# Application icon: single source of truth is 软件图标\JIAOLONG.*
$iconDir = Join-Path $root '软件图标'
$iconIco = Join-Path $iconDir 'JIAOLONG.ico'
$iconPng = Join-Path $iconDir 'JIAOLONG.png'
if (Test-Path $iconIco) {
    Copy-Item $iconIco (Join-Path $frontendRoot 'launcher\yinglong.ico') -Force
    Copy-Item $iconIco (Join-Path $frontendRoot 'app\windows\runner\resources\app_icon.ico') -Force
}
if (Test-Path $iconPng) {
    New-Item -ItemType Directory -Force -Path (Join-Path $frontendRoot 'app\assets') | Out-Null
    Copy-Item $iconPng (Join-Path $frontendRoot 'app\assets\yinglong_icon.png') -Force
}

if ($Jobs -le 0) {
    $Jobs = [Environment]::ProcessorCount
}

function Write-Step([string]$message) {
    Write-Host "[build] $message" -ForegroundColor Cyan
}

function Invoke-Cmd([string]$command) {
    cmd.exe /c $command
    if ($LASTEXITCODE -ne 0) {
        throw "command failed ($LASTEXITCODE): $command"
    }
}

function Copy-Into([string]$source, [string]$target) {
    if (-not (Test-Path $source)) { return }
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    Copy-Item -Path (Join-Path $source '*') -Destination $target -Recurse -Force
}

function Reset-PackagedEngineConfig([string]$ConfigPath) {
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return }

    $dataPathKeys = @(
        'nand_directory',
        'sdmc_directory',
        'load_directory',
        'dump_directory',
        'tas_directory',
        'save_directory'
    )
    $section = ''
    $backendSet = $false
    $output = New-Object System.Collections.Generic.List[string]

    foreach ($line in [System.IO.File]::ReadAllLines($ConfigPath)) {
        $trimmed = $line.Trim()
        if ($trimmed.StartsWith('[') -and $trimmed.EndsWith(']')) {
            $section = $trimmed
        }

        if ($section -eq '[Data%20Storage]' -and
            $trimmed -match '^([A-Za-z0-9_]+)(?:\\default)?=' -and
            $dataPathKeys -contains $Matches[1]) {
            continue
        }

        if ($section -eq '[Renderer]' -and $trimmed -match '^backend\s*=') {
            $output.Add('backend=1')
            $backendSet = $true
            continue
        }

        $output.Add($line)
    }

    if (-not $backendSet) {
        $rendererIndex = $output.IndexOf('[Renderer]')
        if ($rendererIndex -ge 0) {
            $output.Insert($rendererIndex + 1, 'backend=1')
        } else {
            $output.Add('[Renderer]')
            $output.Add('backend=1')
        }
    }

    [System.IO.File]::WriteAllLines(
        $ConfigPath, $output.ToArray(), [System.Text.UTF8Encoding]::new($false))
}

function Get-DistJunctions([string]$Root) {
    if (-not (Test-Path -LiteralPath $Root)) { return @() }
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $result = New-Object System.Collections.ArrayList
    $pending = New-Object System.Collections.Stack
    $pending.Push((Get-Item -LiteralPath $Root))
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        $children = @(Get-ChildItem -LiteralPath $directory.FullName -Force -Directory -ErrorAction SilentlyContinue)
        foreach ($item in $children) {
            if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                $targets = @($item.Target)
                if ($targets.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$targets[0])) {
                    continue
                }
                $targetText = [string]$targets[0]
                if ($targetText.StartsWith('\\?\')) {
                    $targetText = $targetText.Substring(4)
                }
                if ($targetText.StartsWith('Global\')) {
                    $targetText = $targetText.Substring(7)
                }
                if (-not [System.IO.Path]::IsPathRooted($targetText)) {
                    $targetText = Join-Path $item.Parent.FullName $targetText
                }
                $targetFull = [System.IO.Path]::GetFullPath($targetText)
                $relativeTarget = $null
                if ($targetFull.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $relativeTarget = $targetFull.Substring($rootFull.Length)
                }
                [void]$result.Add([pscustomobject]@{
                    LinkRelative = $item.FullName.Substring($rootFull.Length)
                    Target = $targetFull
                    TargetRelative = $relativeTarget
                })
                continue
            }
            $pending.Push($item)
        }
    }
    return $result.ToArray()
}

function Remove-DirectoryLink([string]$Path) {
    Invoke-Cmd "rmdir `"$Path`""
}

function New-DirectoryLink([string]$Path, [string]$Target) {
    if (Test-Path -LiteralPath $Path) {
        throw "directory link already exists: $Path"
    }
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    Invoke-Cmd "mklink /J `"$Path`" `"$Target`""
}

# ---------------------------------------------------------------- 0. sanity
if (-not (Test-Path $vcvars)) { throw "MSVC not found: $vcvars" }
if (-not (Test-Path $flutter)) { throw "flutter not found: $flutter" }
if (Test-Path $distDir) {
    Get-Process -Name yinglong, eden-cli -ErrorAction SilentlyContinue | Stop-Process -Force
}

# ------------------------------------------------- 1. native + engine build
Write-Step 'configure CMake'
$cxx26 = Join-Path $frontendRoot 'engine\cmake-cxx26.cmake'
$native = Join-Path $frontendRoot 'native'
$cmakeArgs = @(
    '-G', 'Ninja',
    '-DCMAKE_BUILD_TYPE=Release',
    '-DENABLE_QT=OFF',
    '-DENABLE_WEB_SERVICE=OFF',
    '-DYUZU_TESTS=OFF',
    '-DENABLE_UPDATE_CHECKER=OFF',
    '-DARCHITECTURE=x86_64',
    '-DARCHITECTURE_x86_64=ON',
    '-DCMAKE_C_FLAGS=/DARCHITECTURE_x86_64=1',
    '-DCMAKE_CXX_FLAGS=/DARCHITECTURE_x86_64=1',
    "-DCMAKE_PROJECT_INCLUDE=$cxx26",
    "-DYINGLONG_NATIVE_DIR=$native"
) -join ' '

Invoke-Cmd "call `"$vcvars`" >nul && cd /d `"$root`" && cmake -S `"$edenSource`" -B `"$buildDir`" $cmakeArgs"

Write-Step 'build engine and native tools'
Invoke-Cmd "call `"$vcvars`" >nul && cd /d `"$root`" && cmake --build `"$buildDir`" --target yuzu-cmd eden_host eden_pack yinglong_launcher --parallel $Jobs"

$engineExe = Join-Path $buildDir 'bin\eden-cli.exe'
$hostDll = Join-Path $buildDir 'bin\eden_host.dll'
$packTool = Join-Path $buildDir 'bin\eden_pack.exe'
$launcherExe = Join-Path $buildDir 'bin\yinglong_launcher.exe'
foreach ($file in @($engineExe, $hostDll, $packTool, $launcherExe)) {
    if (-not (Test-Path $file)) { throw "missing build output: $file" }
}

# ------------------------------------------------------------ 2. frontend
$flutterOut = Join-Path $frontendRoot 'app\build\windows\x64\runner\Release'
if (-not $SkipFlutter) {
    Write-Step 'build Flutter frontend'
    Invoke-Cmd "cd /d `"$(Join-Path $frontendRoot 'app')`" && `"$flutter`" build windows --release --no-pub --dart-define=YINGLONG_VERSION=$Version"
}
if (-not (Test-Path (Join-Path $flutterOut 'yinglong.exe'))) {
    throw "frontend build missing: $flutterOut"
}

# ------------------------------------------------------------- 3. staging
Write-Step 'stage pak payload'
if (Test-Path $stageDir) { Remove-Item $stageDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
Copy-Item (Join-Path $flutterOut '*') $stageDir -Recurse -Force
Copy-Item $hostDll $stageDir -Force

# --------------------------------------------------------- 4. dist layout
Write-Step 'assemble dist'
$restoreState = Join-Path $root '.build\dist-restore.json'
if (Test-Path -LiteralPath $restoreState) {
    throw "previous packaging did not finish restoring user data; restore from .build backups and remove $restoreState before rebuilding"
}
$frontBackup = Join-Path $root '.build\frontend-backup'
$engineUserBackup = Join-Path $root '.build\engine-user-backup'
$frontLive = Join-Path $distDir 'yinglong\frontend'
$engineUserLive = Join-Path $distDir 'yinglong\engine\user'
$frontJunctions = @()
$engineJunctions = @()
if (Test-Path -LiteralPath $frontLive) {
    $frontJunctions = @(Get-DistJunctions -Root $frontLive)
}
if (Test-Path -LiteralPath $engineUserLive) {
    $engineJunctions = @(Get-DistJunctions -Root $engineUserLive)
}
@{
    front = @($frontJunctions)
    engine = @($engineJunctions)
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $restoreState -Encoding UTF8
if (Test-Path -LiteralPath $frontBackup) { Remove-Item $frontBackup -Recurse -Force }
if (Test-Path -LiteralPath $engineUserBackup) { Remove-Item $engineUserBackup -Recurse -Force }
if (Test-Path -LiteralPath $frontLive) {
    foreach ($junction in $frontJunctions) {
        Remove-DirectoryLink -Path (Join-Path $frontLive $junction.LinkRelative)
    }
    Move-Item $frontLive $frontBackup -Force
}
if (Test-Path -LiteralPath $engineUserLive) {
    foreach ($junction in $engineJunctions) {
        Remove-DirectoryLink -Path (Join-Path $engineUserLive $junction.LinkRelative)
    }
    Move-Item $engineUserLive $engineUserBackup -Force
}
if (Test-Path $distDir) { Remove-Item $distDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $distDir | Out-Null
Copy-Item $launcherExe (Join-Path $distDir 'Yinglong.exe') -Force

$engineDir = Join-Path $distDir 'yinglong\engine'
$frontDir = Join-Path $distDir 'yinglong\frontend'
New-Item -ItemType Directory -Force -Path $engineDir, $frontDir, (Join-Path $distDir 'yinglong\runtime') | Out-Null
if (Test-Path $frontBackup) {
    Copy-Item (Join-Path $frontBackup '*') $frontDir -Recurse -Force
    foreach ($junction in $frontJunctions) {
        $target = $junction.Target
        if (-not [string]::IsNullOrEmpty($junction.TargetRelative)) {
            $target = Join-Path $frontDir $junction.TargetRelative
        }
        New-DirectoryLink -Path (Join-Path $frontDir $junction.LinkRelative) -Target $target
    }
}
if (Test-Path $engineUserBackup) {
    $engineUserDest = Join-Path $engineDir 'user'
    New-Item -ItemType Directory -Force -Path $engineUserDest | Out-Null
    Copy-Item (Join-Path $engineUserBackup '*') $engineUserDest -Recurse -Force
    foreach ($junction in $engineJunctions) {
        $target = $junction.Target
        if (-not [string]::IsNullOrEmpty($junction.TargetRelative)) {
            $target = Join-Path $engineUserDest $junction.TargetRelative
        }
        New-DirectoryLink -Path (Join-Path $engineUserDest $junction.LinkRelative) -Target $target
    }
    Write-Step 'sanitize packaged engine config'
    Reset-PackagedEngineConfig -ConfigPath (Join-Path $engineUserDest 'config\sdl2-config.ini')
    $defaultTemplate = Join-Path $engineUserDest 'config\sdl2-default.ini'
    if (Test-Path -LiteralPath $defaultTemplate) {
        Remove-Item -LiteralPath $defaultTemplate -Force
    }
}
Remove-Item -LiteralPath $restoreState -Force

# Engine payload: eden-cli plus the shader compilers and the MSVC runtime.
Copy-Item $engineExe (Join-Path $engineDir 'eden-cli.exe') -Force
foreach ($name in @('d3dcompiler_47.dll', 'dxcompiler.dll', 'dxil.dll')) {
    $candidate = Join-Path $backupRelease $name
    if (Test-Path $candidate) { Copy-Item $candidate $engineDir -Force }
}
$redist = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Redist\MSVC\14.52.37025\x64'
if (Test-Path $redist) {
    Get-ChildItem $redist -Recurse -File -Filter '*.dll' -ErrorAction SilentlyContinue |
        ForEach-Object { Copy-Item $_.FullName $engineDir -Force }
}

$pakPath = Join-Path $distDir 'Yinglong.pak'
Write-Step 'create pak'
& $packTool pack --input $stageDir --output $pakPath --product 'Yinglong' --version $Version
if ($LASTEXITCODE -ne 0) { throw "pak pack failed ($LASTEXITCODE)" }

Write-Step 'verify pak'
& $packTool verify --input $pakPath
if ($LASTEXITCODE -ne 0) { throw "pak verify failed ($LASTEXITCODE)" }

# ------------------------------------------------------------ 5. manifest
$sha = (Get-FileHash $pakPath -Algorithm SHA256).Hash.ToLowerInvariant()
$manifest = [ordered]@{
    name = 'Yinglong'
    version = $Version
    format = 'JLPK0001'
    pakSha256 = $sha
    engine = 'eden-cli'
    engineExe = 'eden-cli.exe'
    builtAt = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')
}
$manifest | ConvertTo-Json | Set-Content (Join-Path $distDir 'version.json') -Encoding UTF8

# ---------------------------------------------------------------- 6. zip
if (-not $NoZip) {
    Write-Step "create dist\Yinglong-$Version.zip"
    $zip = Join-Path $frontendRoot "dist\Yinglong-$Version.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $distDir, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
}

# ------------------------------------------------------------ 7. release
if ($Release) {
    Write-Step 'create Windows release package'
    $releaseRoot = Join-Path $frontendRoot 'dist\release'
    $releaseName = "Yinglong-$Version-win-x64"
    $releaseDir = Join-Path $releaseRoot $releaseName
    if (Test-Path $releaseDir) { Remove-Item $releaseDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null

    foreach ($name in @('Yinglong.exe', 'Yinglong.pak', 'version.json')) {
        $source = Join-Path $distDir $name
        if (-not (Test-Path $source)) { throw "missing release input: $source" }
        Copy-Item $source (Join-Path $releaseDir $name) -Force
    }
    foreach ($name in @('README.md', 'LICENSE')) {
        $source = Join-Path $root $name
        if (Test-Path $source) { Copy-Item $source (Join-Path $releaseDir $name) -Force }
    }

    # Engine payload: launcher only extracts the frontend runtime from the pak,
    # the emulator executable and its DLLs must ship next to it (without user
    # data: keys, firmware, saves and settings stay out of the release).
    $engineSource = Join-Path $distDir 'yinglong\engine'
    if (-not (Test-Path $engineSource)) { throw "missing release input: $engineSource" }
    $engineTarget = Join-Path $releaseDir 'yinglong\engine'
    New-Item -ItemType Directory -Force -Path $engineTarget | Out-Null
    Get-ChildItem $engineSource -File | ForEach-Object {
        Copy-Item $_.FullName (Join-Path $engineTarget $_.Name) -Force
    }
    Get-ChildItem $engineSource -Directory | Where-Object { $_.Name -ne 'user' } | ForEach-Object {
        Copy-Item $_.FullName (Join-Path $engineTarget $_.Name) -Recurse -Force
    }

    $releaseZip = Join-Path $releaseRoot "$releaseName.zip"
    if (Test-Path $releaseZip) { Remove-Item $releaseZip -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $releaseDir, $releaseZip,
        [System.IO.Compression.CompressionLevel]::Optimal, $false)
    $releaseSha = (Get-FileHash $releaseZip -Algorithm SHA256).Hash.ToLowerInvariant()
    [System.IO.File]::WriteAllText(
        "$releaseZip.sha256",
        "$releaseSha  $releaseName.zip`n",
        [System.Text.UTF8Encoding]::new($false))
    Write-Step "release: $releaseZip ($([math]::Round((Get-Item $releaseZip).Length / 1MB, 1)) MB)"
    Write-Step "sha256: $releaseSha"
}

Write-Step "done: $distDir ($([math]::Round(((Get-ChildItem $distDir -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 1)) MB)"

[Environment]::Exit(0)
