# LanDrop Windows 打包脚本：在 Windows 环境下编译并输出绿色包到项目根目录 .\dist\
# 前置依赖：Flutter SDK + Visual Studio (Desktop development with C++)
# 用法：powershell -ExecutionPolicy Bypass -File .\scripts\package_windows.ps1

$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$DesktopDir = Join-Path $RootDir "desktop"
$DistDir = Join-Path $RootDir "dist"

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

$ZipPath = Join-Path $DistDir "LanDrop-$Version-Windows-x64.zip"
if (Test-Path $ZipPath) {
  Remove-Item -Force $ZipPath
}

Write-Host "==> 打包 $ZipPath ..."
Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal

# 追加或刷新 SHA256
$Hash = (Get-FileHash -Algorithm SHA256 $ZipPath).Hash.ToLower()
$SumFile = Join-Path $DistDir "SHA256SUMS-windows.txt"
"$Hash  $(Split-Path -Leaf $ZipPath)" | Set-Content -Encoding UTF8 $SumFile

Write-Host "打包完成: $ZipPath"
