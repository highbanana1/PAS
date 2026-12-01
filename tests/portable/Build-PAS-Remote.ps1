param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$Version = 'v1',
    [Parameter(Mandatory)][string]$GodotExecutable,
    [string]$GodotLicense = 'D:\games\steamapps\common\Godot Engine\LICENSE.txt',
    [string[]]$RuntimeDependency = @(),
    [string]$RelayProbeBundle = ''
)

$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^[A-Za-z0-9._-]+$') { throw 'Invalid version.' }
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$name = "PAS-Remote-Input-Test-win64-$Version"
$bundle = Join-Path $output $name
$zip = "$bundle.zip"
if ((Test-Path -LiteralPath $bundle) -or (Test-Path -LiteralPath $zip)) { throw "Output already exists: $name" }
$project = Join-Path $bundle 'project'
$runtime = Join-Path $bundle 'runtime'
New-Item -ItemType Directory -Path $project,$runtime | Out-Null
$paths = @('asset','config','maps','scene','shaders','addons/pas_map_runtime','project.godot',
    'icon.svg','icon.svg.import','tests/pas_bot.gd','tests/pas_player_inputs.gd','tests/pas_remote_host.gd')
$files = git -C $repo -c core.quotePath=false ls-files -- $paths
if ($LASTEXITCODE -ne 0) { throw 'Cannot list the tracked PAS project files.' }
foreach ($file in $files) {
    $target = Join-Path $project $file
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo $file) -Destination $target
}
foreach ($file in @('tests/pas_bot.gd','tests/pas_player_inputs.gd','tests/pas_remote_host.gd')) {
    if (-not (Test-Path -LiteralPath (Join-Path $project $file))) { throw "Missing tracked file: $file" }
}
$prj = Join-Path $project 'project.godot'
$settings = Get-Content -LiteralPath $prj -Raw -Encoding UTF8
$settings = $settings -replace '(?ms)^\[(?:autoload|editor_plugins)\]\r?\n.*?(?=^\[|\z)', ''
$settings = $settings -replace '(?m)^config/name="PAS"(?=\r?$)', 'config/name="PAS Remote Input Test"'
[IO.File]::WriteAllText($prj, $settings, [Text.UTF8Encoding]::new($false))

$engine = Join-Path $runtime 'godot.exe'
Copy-Item -LiteralPath $GodotExecutable -Destination $engine
Copy-Item -LiteralPath $GodotLicense -Destination (Join-Path $runtime 'GODOT_LICENSE.txt')
foreach ($file in $RuntimeDependency) { Copy-Item -LiteralPath $file -Destination $runtime }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Start-Test.ps1') -Destination $bundle
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'README.txt') -Destination $bundle
foreach ($role in @('Host','Bot')) {
    $cmd = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Start-Test.ps1`" -Role $role %*`r`nset PAS_EXIT=%ERRORLEVEL%`r`npause`r`nexit /b %PAS_EXIT%`r`n"
    [IO.File]::WriteAllText((Join-Path $bundle "Start-$role.cmd"), $cmd, [Text.Encoding]::ASCII)
}
if ($RelayProbeBundle) {
    $probe = Join-Path $bundle 'Relay-Probe'
    New-Item -ItemType Directory -Path $probe | Out-Null
    foreach ($file in @('project','Start-DirectProbe.ps1','PAS-Direct-Probe.cmd','README.txt')) {
        Copy-Item -LiteralPath (Join-Path $RelayProbeBundle $file) -Destination $probe -Recurse
    }
    $launch = Join-Path $probe 'Start-DirectProbe.ps1'
    $source = Get-Content -LiteralPath $launch -Raw -Encoding UTF8
    $source = $source.Replace("'runtime\godot.exe'", "'..\runtime\godot.exe'")
    [IO.File]::WriteAllText($launch, $source, [Text.UTF8Encoding]::new($false))
}
$importOut = Join-Path $output "$name-import.log"
$importErr = Join-Path $output "$name-import-errors.log"
$import = Start-Process -FilePath $engine -WindowStyle Hidden -Wait -PassThru `
    -ArgumentList @('--headless','--path',('"' + $project + '"'),'--editor','--import') `
    -RedirectStandardOutput $importOut -RedirectStandardError $importErr
if ($import.ExitCode -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $project '.godot\global_script_class_cache.cfg'))) {
    throw "Godot import did not complete. See $importErr"
}
# Preserve only the portable Godot resource caches. Do not package editor or shader state.
$scriptCache = @('global_script_class_cache.cfg','uid_cache.bin','imported')
Get-ChildItem -LiteralPath (Join-Path $project '.godot') -Force | Where-Object { $_.Name -notin $scriptCache } | ForEach-Object {
    $cacheRoot = [IO.Path]::GetFullPath((Join-Path $project '.godot')) + [IO.Path]::DirectorySeparatorChar
    $target = (Resolve-Path -LiteralPath $_.FullName).Path
    if (($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        -not $target.StartsWith($cacheRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected Godot cache path.' }
    Remove-Item -LiteralPath $target -Recurse -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($bundle, $zip, [IO.Compression.CompressionLevel]::Optimal, $true)
Get-Item -LiteralPath $zip | Select-Object FullName,Length
Get-FileHash -LiteralPath $zip -Algorithm SHA256
