# Runs Edge in Chrome from a normal local copy. Flutter cannot reliably build
# from this OneDrive-backed checkout because cloud placeholder files fail its
# writability checks; source changes still remain in this checkout.
param(
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$FlutterArgs
)

$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $MyInvocation.MyCommand.Path
$previewPort = 65429
$statePath = Join-Path $source '.web-preview-state.json'

function Get-EdgeSha256 {
  param([string]$Path, [System.IO.Stream]$InputStream)
  # Windows PowerShell 5 has Get-FileHash, but some constrained launchers do
  # not expose it. Keep the preview identity check working in both places: an
  # unavailable hash command must never prevent the app from starting.
  if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) {
    if ($null -ne $InputStream) {
      return (Get-FileHash -InputStream $InputStream -Algorithm SHA256).Hash
    }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
  }
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    if ($null -ne $InputStream) {
      return ([BitConverter]::ToString($sha.ComputeHash($InputStream))).Replace('-', '')
    }
    $file = [System.IO.File]::OpenRead($Path)
    try {
      return ([BitConverter]::ToString($sha.ComputeHash($file))).Replace('-', '')
    } finally {
      $file.Dispose()
    }
  } finally {
    $sha.Dispose()
  }
}

function Get-EdgeBuildId {
  param([string]$Root)
  try {
    $rev = (& git -C $Root rev-parse --short HEAD 2>$null).Trim()
  } catch {
    $rev = $null
  }
  if ([string]::IsNullOrWhiteSpace($rev)) {
    return 'local'
  }
  $dirtyFiles = @(
    & git -C $Root -c core.safecrlf=false diff --name-only HEAD 2>$null
    & git -C $Root -c core.safecrlf=false ls-files --others --exclude-standard 2>$null
  ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
    Sort-Object -Unique
  if ($dirtyFiles.Count -gt 0) {
    # `revision-dirty` is not a build identity: every later edit reused the
    # same local server, so the browser could be showing an old UI while the
    # source (and the status file) claimed it was current. Fingerprint the
    # actual dirty files, including untracked ones, rather than merely noting
    # that there are some. The file name joins the digest so a delete/rename
    # is observable even if two files happen to share content.
    $manifest = foreach ($relative in $dirtyFiles) {
      $file = Join-Path $Root $relative
      if (Test-Path -LiteralPath $file -PathType Leaf) {
        $hash = Get-EdgeSha256 -Path $file
        "$relative`:$hash"
      } else {
        "$relative`:missing"
      }
    }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($manifest -join "`n"))
    $stream = [IO.MemoryStream]::new($bytes)
    try {
      $fingerprint = (Get-EdgeSha256 -InputStream $stream).Substring(0, 12).ToLowerInvariant()
    } finally {
      $stream.Dispose()
    }
    return ($rev + '-dirty-' + $fingerprint)
  }
  return $rev
}

function Read-PreviewState {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
  } catch {
    return $null
  }
}

function Write-PreviewState {
  param(
    [string]$Path,
    [string]$BuildId,
    [string]$Revision,
    [bool]$Dirty
  )
  $payload = [ordered]@{
    buildId   = $BuildId
    revision  = $Revision
    dirty     = $Dirty
    port      = $previewPort
    startedAt = (Get-Date).ToUniversalTime().ToString('o')
  }
  $payload | ConvertTo-Json | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Stop-PreviewListener {
  param([int]$Port)
  $listeners = @(
    Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
  )
  foreach ($l in $listeners) {
    if ($null -eq $l) { continue }
    Stop-Process -Id $l.OwningProcess -Force -ErrorAction SilentlyContinue
  }
  if ($listeners.Count -gt 0) {
    Start-Sleep -Seconds 2
  }
}

function Test-FlutterPreview {
  param([int]$Port)
  $uri = 'http://localhost:' + $Port + '/'
  try {
    $response = Invoke-WebRequest -UseBasicParsing -Uri $uri -TimeoutSec 3
    return ($response.StatusCode -eq 200 -and $response.Content -match 'flutter_bootstrap')
  } catch {
    return $false
  }
}

$buildId = Get-EdgeBuildId -Root $source
if ($buildId -match '^(.+)-dirty-[0-9a-f]+$') {
  $revision = $Matches[1]
} elseif ($buildId -eq 'local') {
  $revision = 'local changes'
} else {
  $revision = $buildId
}
$dirty = $buildId -match '-dirty-[0-9a-f]+$'

# Stable port keeps Web Bluetooth permission and the local app database.
# Reuse the server only when this checkout matches what that server was built from.
$normalLaunch = $FlutterArgs.Count -eq 0
if ($normalLaunch) {
  $existing = Get-NetTCPConnection -LocalPort $previewPort -State Listen -ErrorAction SilentlyContinue
  if ($existing -and (Test-FlutterPreview -Port $previewPort)) {
    $state = Read-PreviewState -Path $statePath
    if ($null -ne $state -and $state.buildId -eq $buildId) {
      Write-Host ('PicoWhoop is already running with the current source (' + $buildId + ').')
      Write-Host ('Opening http://localhost:' + $previewPort + ' - no rebuild needed.')
      Start-Process ('http://localhost:' + $previewPort)
      exit 0
    }
    Write-Host ''
    Write-Host 'Source changed since the preview on port 65429 was started.'
    if ($null -ne $state) {
      Write-Host ('  Running server: ' + $state.buildId)
    } else {
      Write-Host '  Running server: (unknown - no state file)'
    }
    Write-Host ('  This checkout:  ' + $buildId)
    Write-Host 'Stopping the old Flutter server and deploying a fresh build...'
    Write-Host ''
    Stop-PreviewListener -Port $previewPort
  }
}

$preview = Join-Path $env:TEMP ('openstrap-edge-web-preview-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $preview | Out-Null

Write-Host ('OpenStrap source revision: ' + $revision + $(if ($dirty) { ' (uncommitted changes)' } else { '' }))
Write-Host ('Build id: ' + $buildId)
Write-Host ('Fresh preview: ' + $preview)

& robocopy $source $preview /E `
  /XD .git .flutter-appdata .pub-cache .generated-l10n protocol-research build `
  /XF '*.db' '*.sqlite' '*.log' /R:1 /W:1 /NFL /NDL /NJH /NJS
if ($LASTEXITCODE -gt 7) {
  throw ('Could not prepare the local web preview (robocopy exit code ' + $LASTEXITCODE + ').')
}

Get-ChildItem -LiteralPath $preview -Recurse -Force | ForEach-Object {
  if ($_.Attributes -band [IO.FileAttributes]::ReadOnly) {
    $_.Attributes = $_.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
  }
}

$defaultRun = $normalLaunch
if ($defaultRun) {
  Write-PreviewState -Path $statePath -BuildId $buildId -Revision $revision -Dirty $dirty
  # Debug `flutter run` on Windows often times out attaching Chrome's DWDS
  # debugger (Future not completed after 5s) even when compile succeeded.
  # Release avoids the debug service; set PICO_WHOOP_WEB_DEBUG=1 for hot reload.
  $FlutterArgs = @(
    'run', '-d', 'chrome',
    '--web-hostname', 'localhost',
    '--web-port', ($previewPort.ToString())
  )
  if ($env:PICO_WHOOP_WEB_DEBUG -ne '1') {
    $FlutterArgs += '--release'
  }
}

Push-Location $preview
try {
  $env:OPENSTRAP_PUB_CACHE = Join-Path $source '.pub-cache'
  if ($defaultRun) {
    # This checkout carries the resolved packages in its local cache. Prefer
    # the offline resolution so launching a local preview never depends on
    # pub.dev being reachable (and therefore cannot fail before Chrome opens
    # merely because a package-advisory request was blocked).
    & powershell -ExecutionPolicy Bypass -File .\flutter-local.ps1 pub get --offline
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  }
  & powershell -ExecutionPolicy Bypass -File .\flutter-local.ps1 @FlutterArgs
  $exit = $LASTEXITCODE
  # Debug attach can fail after a good compile; if the app is listening, use it.
  if ($exit -ne 0 -and $defaultRun -and (Test-FlutterPreview -Port $previewPort)) {
    Write-Host ''
    Write-Host 'Flutter reported an error (often the Chrome debug service), but PicoWhoop is up:'
    Write-Host ('  http://localhost:' + $previewPort)
    Write-Host 'Keep this window open while you use the app.'
    exit 0
  }
  exit $exit
} finally {
  Pop-Location
}
