# LanDrop Windows 打包脚本：在 Windows 环境下编译并通过 Inno Setup 生成原生安装程序 (.exe) 到 .\dist\
# 前置依赖：Flutter SDK + Visual Studio (Desktop development with C++) + Inno Setup 6 (ISCC.exe)
# 用法：powershell -ExecutionPolicy Bypass -File .\scripts\package_windows.ps1

$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$DesktopDir = Join-Path $RootDir "desktop"
$DistDir = Join-Path $RootDir "dist"
$IssScript = Join-Path $PSScriptRoot "windows_installer.iss"
$IconPath = Join-Path $DesktopDir "windows\runner\resources\app_icon.ico"

# 解析版本号
$Pubspec = Get-Content (Join-Path $DesktopDir "pubspec.yaml")
$VersionLine = ($Pubspec | Where-Object { $_ -match "^version:\s*(.+)$" } | Select-Object -First 1)
$Version = ($VersionLine -replace "^version:\s*", "").Split("+")[0].Trim()

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

Write-Host "==> 编译 Windows Release..."
Push-Location $DesktopDir
try {
  flutter pub get
  flutter build windows --release
} finally {
  Pop-Location
}

$ReleaseDir = Join-Path $DesktopDir "build\windows\x64\runner\Release"
if (-not (Test-Path $ReleaseDir)) {
  throw "未找到 Windows 编译产物目录: $ReleaseDir"
}

# 定位 Inno Setup 编译器 ISCC.exe
$IsccCandidates = @(
  (Get-Command iscc -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
  "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
  "C:\Program Files\Inno Setup 6\ISCC.exe"
) | Where-Object { $_ -and (Test-Path $_) }

$IsccPath = $IsccCandidates | Select-Object -First 1
if (-not $IsccPath) {
  throw "未找到 Inno Setup 6 (ISCC.exe)，请先安装 Inno Setup 6（如 choco install innosetup -y）"
}

$SetupPath = Join-Path $DistDir "LanDrop-$Version-Windows-x64-Setup.exe"
if (Test-Path $SetupPath) {
  Remove-Item -Force $SetupPath
}

Write-Host "==> 使用 Inno Setup 生成安装程序: $SetupPath ..."
& $IsccPath `
  "/DMyAppVersion=$Version" `
  "/DMySourceDir=$ReleaseDir" `
  "/DMyOutputDir=$DistDir" `
  "/DMyIconPath=$IconPath" `
  $IssScript

if ($LASTEXITCODE -ne 0 -or -not (Test-Path $SetupPath)) {
  throw "Inno Setup 打包失败 (exit code: $LASTEXITCODE)"
}

# 生成 SHA256
$Hash = (Get-FileHash -Algorithm SHA256 $SetupPath).Hash.ToLower()
$SumFile = Join-Path $DistDir "SHA256SUMS-windows.txt"
"$Hash  $(Split-Path -Leaf $SetupPath)" | Set-Content -Encoding UTF8 $SumFile

Write-Host "打包完成: $SetupPath"
