param(
    [Parameter(Mandatory)][ValidateSet('host','bot')][string]$Role,
    [string]$Address = '',
    [ValidateRange(1,65535)][int]$Port = 24577,
    [ValidateRange(5,1800)][int]$WaitSeconds = 180
)

$ErrorActionPreference = 'Stop'
$engine = Join-Path $PSScriptRoot 'runtime\godot.exe'
$project = Join-Path $PSScriptRoot 'project'
if (-not (Test-Path -LiteralPath $engine) -or -not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))) {
    throw 'Extract the entire PAS ZIP before launching.'
}
$testArgs = @("--port=$Port")
if ($Role -eq 'host') {
    $script = 'res://tests/pas_remote_host.gd'
    $testArgs += "--wait-seconds=$WaitSeconds"
    Write-Host "PAS host will wait $WaitSeconds seconds for the bot on UDP port $Port."
} else {
    if (-not $Address) { $Address = (Read-Host 'Host IP address or network name').Trim() }
    if ($Address -notmatch '^[A-Za-z0-9.:-]{1,253}$') { throw 'Enter an IP address or host name without a port.' }
    $script = 'res://tests/pas_bot.gd'
    $testArgs += @("--address=$Address", '--scripted')
    Write-Host "PAS bot connecting to ${Address}:$Port."
}

$logFolder = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
$runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$stdout = Join-Path $logFolder "$Role-$runId.log"
$stderr = Join-Path $logFolder "$Role-$runId-errors.log"
Write-Host "Log: $stdout"
$launch = @('--headless','--path',('"' + $project + '"'),'--script',$script,'--') + $testArgs
$process = Start-Process -FilePath $engine -ArgumentList $launch -WindowStyle Hidden -Wait -PassThru `
    -RedirectStandardOutput $stdout -RedirectStandardError $stderr
Get-Content -LiteralPath $stdout
if ((Get-Item -LiteralPath $stderr).Length -gt 0) { Get-Content -LiteralPath $stderr }
exit $process.ExitCode
