param(
    [ValidateSet('full', 'lite', 'both')][string]$Flavor = 'both',
    [ValidateSet('universal', 'all')][string]$Package = 'all'
)

# Native Windows equivalent of build-apks.sh. No Git Bash required.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$flutter = 'D:\Saikishor\tools\flutter\bin\flutter.bat'
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:JAVA_TOOL_OPTIONS = '-Djava.net.preferIPv4Stack=true'
$resultPath = Join-Path $root 'mobile\build\apk-builder-result.json'
$buildLock = $null
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function Invoke-FlutterBuild([string[]]$BuildArguments) {
    Write-Output ("Running: flutter " + ($BuildArguments -join ' '))
    # Windows PowerShell treats native stderr as ErrorRecords. Flutter's exit code,
    # rather than a Java startup warning on stderr, decides whether the build failed.
    $savedPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $flutter @BuildArguments 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $savedPreference }
    if ($code -ne 0) { throw "Flutter exited with code $code." }
}

function Publish-Apk([string]$SourceName, [string]$BuildFlavor, [string]$Abi) {
    $source = Join-Path $root "mobile\build\app\outputs\flutter-apk\$SourceName"
    $name = "Core360-$version-$BuildFlavor-$Abi.apk"
    $target = Join-Path $dist $name
    Copy-Item -LiteralPath $source -Destination "$target.part" -Force
    Move-Item -LiteralPath "$target.part" -Destination $target -Force
    [pscustomobject]@{
        name = $name
        bytes = (Get-Item -LiteralPath $target).Length
        sha256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

try {
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'mobile\build') | Out-Null
    # Also prevents overlapping builds from multiple page instances or CMD windows.
    $buildLock = [IO.File]::Open((Join-Path $root 'mobile\build\apk-builder.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    if (Test-Path -LiteralPath $resultPath) { Remove-Item -LiteralPath $resultPath }
    if (!(Test-Path -LiteralPath $flutter)) { throw "Flutter not found: $flutter" }
    if (!(Test-Path -LiteralPath (Join-Path $env:JAVA_HOME 'bin\java.exe'))) { throw 'Android Studio Java runtime not found.' }
    $pubspec = Get-Content -LiteralPath (Join-Path $root 'mobile\pubspec.yaml') -Raw
    $versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+\d+)?\s*$')
    if (!$versionMatch.Success) { throw 'Cannot read the application version from pubspec.yaml.' }
    $version = $versionMatch.Groups[1].Value
    $dist = Join-Path $root 'dist'
    New-Item -ItemType Directory -Force -Path $dist | Out-Null
    $flavors = if ($Flavor -eq 'both') { @('full', 'lite') } else { @($Flavor) }
    $artifacts = @()
    Push-Location (Join-Path $root 'mobile')
    try {
        foreach ($item in $flavors) {
            Write-Output "BUILD_STEP: Building $item universal APK"
            Invoke-FlutterBuild @('build', 'apk', '--release', '--flavor', $item)
            $artifacts += Publish-Apk "app-$item-release.apk" $item 'universal'
            if ($Package -eq 'all') {
                Write-Output "BUILD_STEP: Building $item ARM APKs"
                Invoke-FlutterBuild @('build', 'apk', '--release', '--flavor', $item, '--split-per-abi')
                foreach ($abi in @('arm64-v8a', 'armeabi-v7a')) {
                    $artifacts += Publish-Apk "app-$abi-$item-release.apk" $item $abi
                }
            }
        }
    } finally { Pop-Location }
    $checksumName = "Core360-$version-$Flavor-$Package-SHA256SUMS.txt"
    $lines = @($artifacts | ForEach-Object { "$($_.sha256)  $($_.name)" })
    [IO.File]::WriteAllText((Join-Path $dist $checksumName), ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
    $result = @{ version = $version; artifacts = @($artifacts); checksums = $checksumName }
    [IO.File]::WriteAllText($resultPath, ($result | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
    Write-Output "BUILD_STEP: Complete - APKs saved in $dist"
} catch {
    Write-Output "Build failed: $($_.Exception.Message)"
    exit 1
} finally {
    if ($null -ne $buildLock) { $buildLock.Dispose() }
}
