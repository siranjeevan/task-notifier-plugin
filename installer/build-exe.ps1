param(
  [string]$Version = "1.1.0",
  [ValidateSet("Release", "Debug", "Profile")]
  [string]$Configuration = "Release",
  [switch]$SkipFlutterBuild
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$pluginDir = Join-Path $repoRoot "antigravity-plugin"
$appDir = Join-Path $repoRoot "app"
$publishDir = Join-Path $PSScriptRoot "publish-x64"
$outputDir = Join-Path $PSScriptRoot "output"
$issPath = Join-Path $PSScriptRoot "AntigravityTaskNotifier.iss"

# Strip leading 'v' if passed (e.g. v1.1.0 -> 1.1.0)
$cleanVersion = $Version.TrimStart('v')

if (-not $SkipFlutterBuild) {
  Write-Host "1/4 Building Antigravity plugin..." -ForegroundColor Cyan
  Push-Location $pluginDir
  try {
    if (Test-Path "package-lock.json") { npm ci } else { npm install }
    npm run build
  } finally {
    Pop-Location
  }

  Write-Host "2/4 Building Flutter Windows ($Configuration)..." -ForegroundColor Cyan
  Push-Location $appDir
  try {
    flutter pub get
    $flutterMode = $Configuration.ToLowerInvariant()
    flutter build windows "--$flutterMode" "--build-name=$cleanVersion"
  } finally {
    Pop-Location
  }
}

$runnerDir = Join-Path $appDir "build\windows\x64\runner\$Configuration"
if (-not (Test-Path (Join-Path $runnerDir "antigravity_task_notifier.exe"))) {
  throw "Built executable not found in $runnerDir"
}

Write-Host "3/4 Staging self-contained bundle + VC++ runtime DLLs..." -ForegroundColor Cyan
if (Test-Path $publishDir) { Remove-Item $publishDir -Recurse -Force }
New-Item -ItemType Directory -Path $publishDir -Force | Out-Null
Copy-Item -Path (Join-Path $runnerDir "*") -Destination $publishDir -Recurse -Force

foreach ($dll in @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")) {
  $sysDll = Join-Path "C:\Windows\System32" $dll
  if (Test-Path $sysDll) {
    Copy-Item -Path $sysDll -Destination $publishDir -Force
  }
}

$isccCandidates = @(
  (Get-Command "ISCC.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source),
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
  "${env:LOCALAPPDATA}\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { $_ -and (Test-Path $_) }

$iscc = $isccCandidates | Select-Object -First 1
if (-not $iscc) {
  throw "ISCC.exe (Inno Setup 6) not found. Install it with: choco install innosetup -y"
}

Write-Host "4/4 Compiling Inno Setup installer..." -ForegroundColor Cyan
New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
& $iscc "/DMyAppVersion=$cleanVersion" $issPath
if ($LASTEXITCODE -ne 0) {
  throw "ISCC.exe exited with code $LASTEXITCODE"
}

$exePath = Join-Path $outputDir "AntigravityTaskNotifier-Setup-$cleanVersion-x64.exe"
if (-not (Test-Path $exePath)) {
  throw "Expected installer not found: $exePath"
}

$hash = (Get-FileHash -Path $exePath -Algorithm SHA256).Hash.ToLowerInvariant()
$exeName = Split-Path $exePath -Leaf
$shaPath = "$exePath.sha256"
Set-Content -Path $shaPath -Value "$hash  $exeName" -Encoding Ascii

Write-Host "Built: $exePath" -ForegroundColor Green
Write-Host "SHA256: $hash ($shaPath)" -ForegroundColor Green
