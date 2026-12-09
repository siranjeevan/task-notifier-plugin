$ErrorActionPreference = "Stop"

$repo = "siranjeevan/task-notifier-plugin"
$apiUrl = "https://api.github.com/repos/$repo/releases/latest"

Write-Host "Fetching latest Antigravity Task Notifier release..." -ForegroundColor Cyan
$headers = @{ "User-Agent" = "AntigravityTaskNotifier-Installer" }
$release = Invoke-RestMethod -Uri $apiUrl -Headers $headers

$exeAsset = $release.assets | Where-Object { $_.name -like "AntigravityTaskNotifier-Setup-*-x64.exe" } | Select-Object -First 1
if (-not $exeAsset) {
  throw "Could not find AntigravityTaskNotifier-Setup-*-x64.exe in release $($release.tag_name)."
}

$shaAsset = $release.assets | Where-Object { $_.name -eq "$($exeAsset.name).sha256" } | Select-Object -First 1
if (-not $shaAsset) {
  throw "Could not find checksum asset $($exeAsset.name).sha256 in release $($release.tag_name)."
}

$tempDir = Join-Path $env:TEMP ("agy-notifier-setup-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

try {
  $exePath = Join-Path $tempDir $exeAsset.name
  $shaPath = Join-Path $tempDir $shaAsset.name

  Write-Host "Downloading $($exeAsset.name)..." -ForegroundColor Cyan
  Invoke-WebRequest -UseBasicParsing -Uri $exeAsset.browser_download_url -OutFile $exePath
  Invoke-WebRequest -UseBasicParsing -Uri $shaAsset.browser_download_url -OutFile $shaPath

  $expectedLine = (Get-Content -Path $shaPath -Raw).Trim()
  $expectedHash = ($expectedLine -split '\s+')[0].ToLowerInvariant()
  $actualHash = (Get-FileHash -Path $exePath -Algorithm SHA256).Hash.ToLowerInvariant()

  if ($expectedHash -ne $actualHash) {
    throw "SHA-256 verification failed! Expected: $expectedHash, Actual: $actualHash"
  }
  Write-Host "SHA-256 verified ($actualHash)." -ForegroundColor Green

  $running = Get-Process -Name "antigravity_task_notifier" -ErrorAction SilentlyContinue
  if ($running) {
    Write-Host "Stopping running Antigravity Task Notifier instance..." -ForegroundColor Yellow
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
  }

  Write-Host "Running silent installer..." -ForegroundColor Cyan
  $proc = Start-Process -FilePath $exePath -ArgumentList "/SILENT", "/NORESTART" -Wait -PassThru
  if ($proc.ExitCode -ne 0) {
    throw "Installer exited with code $($proc.ExitCode)."
  }

  $installedExe = Join-Path $env:LOCALAPPDATA "Programs\AntigravityTaskNotifier\antigravity_task_notifier.exe"
  if (Test-Path $installedExe) {
    $alreadyRunning = Get-Process -Name "antigravity_task_notifier" -ErrorAction SilentlyContinue
    if (-not $alreadyRunning) {
      Start-Process -FilePath $installedExe -ArgumentList "--minimized"
    }
  }

  Write-Host "Antigravity Task Notifier ($($release.tag_name)) installed successfully!" -ForegroundColor Green
} finally {
  if (Test-Path $tempDir) {
    Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
