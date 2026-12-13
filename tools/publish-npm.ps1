#Requires -Version 7
<#
.SYNOPSIS
    Publish dsh-attention-group to the public npm registry, then verify it landed.

.DESCRIPTION
    Publishing needs a credential this repository must never carry. Put an npm
    Automation token in your user-level ~/.npmrc (or run `npm login`) once, then
    this script does the rest:

      1. refuses to start when npm is not authenticated (no half-published state),
      2. shows the version about to be published and the files in the tarball,
      3. publishes with --ignore-scripts and --access public,
      4. reads the package back from the registry and checks the version matches.

    `--otp` is only needed when the account enforces 2FA on publishing.

.EXAMPLE
    pwsh -File tools/publish-npm.ps1
    pwsh -File tools/publish-npm.ps1 -Otp 123456
    pwsh -File tools/publish-npm.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [string] $Otp = '',
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$packageName = 'dsh-attention-group'

Push-Location $root
try {
    $manifest = Get-Content 'package.json' -Raw | ConvertFrom-Json
    $version = $manifest.version
    Write-Host "package : $($manifest.name)@$version"

    # 1. Refuse to start without auth. Publishing is irreversible (npm forbids
    #    re-publishing a version), so a confusing failure at this point is far
    #    cheaper than one after the upload.
    $who = (& npm whoami 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        Write-Host ''
        Write-Host 'npm is not authenticated.' -ForegroundColor Yellow
        Write-Host 'Fix it one of two ways, then run this script again:' -ForegroundColor Yellow
        Write-Host '  a) create an Automation token at https://www.npmjs.com/settings/tokens'
        Write-Host '     and add this line to %USERPROFILE%\.npmrc:'
        Write-Host '       //registry.npmjs.org/:_authToken=<token>'
        Write-Host '  b) run: npm login'
        exit 2
    }
    Write-Host "npm user: $who"

    # 2. Show exactly what would ship.
    if ($DryRun) {
        & npm pack --dry-run --ignore-scripts
        if ($LASTEXITCODE -ne 0) { exit 1 }
        Write-Host ''
        Write-Host 'dry run only — nothing was published' -ForegroundColor Cyan
        exit 0
    }

    # 3. Publish.
    $publishArgs = @('publish', '--access', 'public', '--ignore-scripts')
    if ($Otp) { $publishArgs += "--otp=$Otp" }
    & npm @publishArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host ''
        Write-Host 'publish failed — if it asked for a one-time password, rerun with -Otp <6 digits>' -ForegroundColor Yellow
        exit 1
    }

    # 4. Read it back. A publish that reports success but is not resolvable from
    #    the registry is not a delivered package; the version check makes the
    #    difference visible.
    $published = (& npm view $packageName version 2>&1 | Out-String).Trim()
    Write-Host ''
    Write-Host "registry says: $packageName@$published"
    if ($published -ne $version) {
        Write-Host "MISMATCH: published $version but the registry reports $published" -ForegroundColor Red
        exit 1
    }
    Write-Host "published: https://www.npmjs.com/package/$packageName/v/$version" -ForegroundColor Green
    Write-Host "install  : dsh plugin --profile desktop add $packageName@$version"
}
finally {
    Pop-Location
}
