#requires -Version 7.4
param(
    [switch]$CheckFormatting,
    [switch]$Local
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

# CI isolates generated Git sources; local builds share the IDE's Pub checkout.
if (!$Local) {
    $env:PUB_CACHE = [IO.Directory]::CreateTempSubdirectory('shinga-').FullName
    Write-Host "Private Pub cache: $env:PUB_CACHE"
    if ($env:GITHUB_ENV) { "PUB_CACHE=$env:PUB_CACHE" >> $env:GITHUB_ENV }
}

function Build-Package([string]$path) {
    Push-Location $path
    try { dart run build_runner build } finally { Pop-Location }
}

Push-Location "$PSScriptRoot/.."
try {
    flutter pub get --enforce-lockfile
    if ($CheckFormatting) { dart format --output=none --set-exit-if-changed . }

    $config = Get-Item .dart_tool/package_config.json
    $context = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    $cloud = $context.packages | Where-Object name -eq 'shinga_cloud'
    $library = $context.packages | Where-Object name -eq 'shinga_library'
    $base = [UriBuilder]::new('file', '', -1, $config.FullName).Uri
    $root = [uri]::new($base, $cloud.rootUri).LocalPath
    $libraryRoot = [uri]::new($base, $library.rootUri).LocalPath
    $cache = $env:PUB_CACHE ?? ([uri]$context.pubCache).LocalPath
    if (![IO.Path]::GetRelativePath($cache, $root).StartsWith("git$([IO.Path]::DirectorySeparatorChar)") -or
        !(Test-Path -LiteralPath (Join-Path $root '.git') -PathType Container) -or
        [IO.Path]::GetRelativePath((Join-Path $root 'packages/shinga_library'), $libraryRoot) -ne '.') {
        throw 'Expected shinga_cloud and shinga_library from the same Git checkout in the active Pub cache.'
    }

    # Pub cannot run workspace commands inside its own cache.
    $appCache = $env:PUB_CACHE
    $cloudCache = if ($Local) { Join-Path $config.DirectoryName 'cloud-pub' } else { Join-Path $appCache 'cloud' }
    Push-Location -LiteralPath $root
    try {
        $env:PUB_CACHE = $cloudCache
        dart pub get --enforce-lockfile
        Build-Package packages/shinga_library
        Build-Package .
    } finally {
        $env:PUB_CACHE = $appCache
        Pop-Location
    }

    dart run slang
    Build-Package packages/plugin_protocol
    Build-Package packages/shinga_plugin_sdk
    Build-Package packages/plugin_host_persistence
    Build-Package .
} finally { Pop-Location }
