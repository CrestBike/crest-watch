param(
    [Parameter(Mandatory=$true)][string]$Repo,
    [Parameter(Mandatory=$true)][long]$RunId
)
$ErrorActionPreference = 'Stop'
$cli = Join-Path $env:USERPROFILE '.agents/skills/ios-testflight-no-mac/scripts/asc-deploy.mjs'
$folder = Join-Path $env:USERPROFILE ".crest/watch-builds/$RunId"
New-Item -ItemType Directory -Force -Path $folder | Out-Null
gh run download $RunId --repo $Repo --name crest-watch-testflight --dir $folder
if ($LASTEXITCODE -ne 0) { throw 'Artifact download failed.' }
$manifest = Get-Content -Encoding UTF8 -Raw -LiteralPath (Join-Path $folder 'build.json') | ConvertFrom-Json
if ($manifest.bundleId -ne 'site.bupt.crest.watch' -or [IO.Path]::GetFileName($manifest.ipa) -ne $manifest.ipa) {
    throw 'Unexpected artifact manifest.'
}
$ipa = Join-Path $folder $manifest.ipa
$status = node $cli status
if ($LASTEXITCODE -ne 0) { throw 'ASC lookup failed.' }
$app = (($status -join [Environment]::NewLine) | ConvertFrom-Json).apps | Where-Object bundleId -eq $manifest.bundleId
if (!$app) { throw 'Create an iOS app record for site.bupt.crest.watch in App Store Connect first.' }
node $cli setup-testflight --app-id $app.id
if ($LASTEXITCODE -ne 0) { throw 'TestFlight group setup failed.' }
node $cli upload --ipa $ipa --app-id $app.id --version $manifest.version --build $manifest.build
if ($LASTEXITCODE -ne 0) { throw 'ASC upload failed.' }
$inspection = node $cli status --app-id $app.id
if ($LASTEXITCODE -ne 0) { throw 'Could not verify uploaded build.' }
$builds = (($inspection -join [Environment]::NewLine) | ConvertFrom-Json).selectedApp.builds
$match = $builds | Where-Object { $_.buildNumber -eq $manifest.build } | Select-Object -First 1
if (!$match) { throw 'Upload submitted. The build is not yet listed in App Store Connect.' }
$match | Select-Object buildNumber, processingState, internalBuildState
if ($match.processingState -ne 'VALID' -or $match.internalBuildState -ne 'IN_BETA_TESTING') {
    throw 'The uploaded build is not yet available for internal testing. Check its ASC status before another upload.'
}
