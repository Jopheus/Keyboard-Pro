<#
  install-on-phone.ps1
  Gets the newest Keyboard Pro build onto the iPhone with as few clicks as possible:

    1. (with -Push) pushes your commits to GitHub
    2. waits for the GitHub Actions build of the current commit to finish
    3. downloads KeyboardPro.ipa into build\ (GitHub's zip is unpacked for you)
    4. opens Sideloadly and puts the .ipa path on the clipboard

  Sideloadly has no command-line mode, so the last step is yours: drop the .ipa
  onto Sideloadly (or paste the path) and press Start.

  One-time setup: run  gh auth login  (GitHub needs you signed in to download builds).

  Run:  powershell -ExecutionPolicy Bypass -File scripts\install-on-phone.ps1 -Push
#>
param([switch]$Push)

$ErrorActionPreference = 'Stop'
$repo     = 'Jopheus/Keyboard-Pro'
$workflow = 'Build IPA'
$artifact = 'KeyboardPro-ipa'
$root     = Split-Path $PSScriptRoot -Parent
$outDir   = Join-Path $root 'build'
$ipa      = Join-Path $outDir 'KeyboardPro.ipa'
$sideloadly = Join-Path $env:LOCALAPPDATA 'Sideloadly\sideloadly.exe'

function Stop-WithMessage($msg) { Write-Host $msg -ForegroundColor Red; exit 1 }

gh auth status *> $null
if ($LASTEXITCODE -ne 0) { Stop-WithMessage 'Not signed in to GitHub. Run "gh auth login" once, then try again.' }

Set-Location $root
if ($Push) {
    Write-Host 'Pushing to GitHub...'
    git push
    if ($LASTEXITCODE -ne 0) { Stop-WithMessage 'git push failed.' }
}

$sha = (git rev-parse HEAD).Trim()
Write-Host "Looking for the build of commit $($sha.Substring(0,7))..."

# The run can take a few seconds to appear after a push.
$runId = $null
for ($i = 0; $i -lt 30 -and -not $runId; $i++) {
    $runs = gh run list --repo $repo --workflow $workflow --commit $sha --limit 1 --json databaseId | ConvertFrom-Json
    if ($runs -and $runs.Count -gt 0) { $runId = $runs[0].databaseId } else { Start-Sleep -Seconds 5 }
}
if (-not $runId) { Stop-WithMessage 'No build found for this commit. Was it pushed?' }

Write-Host "Waiting for build $runId to finish (usually a few minutes)..."
gh run watch $runId --repo $repo --exit-status --interval 15
if ($LASTEXITCODE -ne 0) {
    Write-Host 'The build failed. Last lines of the log:' -ForegroundColor Red
    gh run view $runId --repo $repo --log-failed | Select-Object -Last 40
    exit 1
}

Write-Host 'Downloading KeyboardPro.ipa...'
$tmp = Join-Path $outDir 'download'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Force $tmp | Out-Null
gh run download $runId --repo $repo --name $artifact --dir $tmp
if ($LASTEXITCODE -ne 0) { Stop-WithMessage 'Download failed.' }
$found = Get-ChildItem $tmp -Filter *.ipa -Recurse | Select-Object -First 1
if (-not $found) { Stop-WithMessage 'The download had no .ipa in it.' }
Move-Item $found.FullName $ipa -Force
Remove-Item $tmp -Recurse -Force

Set-Clipboard -Value $ipa
Write-Host "Ready: $ipa  (path copied to the clipboard)" -ForegroundColor Green

if (Test-Path $sideloadly) { Start-Process $sideloadly } else { Write-Host 'Sideloadly not found; open it yourself.' }
Start-Process explorer.exe "/select,`"$ipa`""
Write-Host 'In Sideloadly: drag KeyboardPro.ipa from the Explorer window onto it (or click the IPA icon and paste the path), then press Start.'
