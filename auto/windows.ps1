param([Parameter(Mandatory)][ValidateSet('install', 'status', 'remove')][string]$Mode)

$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$taskName = "Youku4kRepairAuto-$($identity.User.Value)"
$data = Join-Path $env:LOCALAPPDATA 'youku-4k-repair'
$installed = Join-Path $data 'auto'
$existing = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue

if ($Mode -eq 'status') {
    if ($existing) {
        Write-Output "Scheduled task: $($existing.State)"
    } else {
        Write-Output 'Scheduled task: not installed'
    }
    $status = Join-Path $data 'auto-status.txt'
    if (Test-Path -LiteralPath $status) {
        Get-Content -LiteralPath $status -Encoding UTF8
    }
    return
}

if ($Mode -eq 'remove') {
    if ($existing) {
        Stop-ScheduledTask -InputObject $existing
        Unregister-ScheduledTask -InputObject $existing -Confirm:$false
    }
    Write-Output 'Automatic patching disabled.'
    return
}

$node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
& $node -e 'if (parseInt(process.versions.node, 10) < 18) process.exit(1)'
if ($LASTEXITCODE -ne 0) { throw 'Node.js 18 or later is required.' }
$repo = Split-Path -Parent $PSScriptRoot
$worker = 'auto\watch.cjs'
$patcher = 'youku-4k-repair\scripts\youku-patch.cjs'
foreach ($file in @($worker, $patcher)) {
    if (!(Test-Path -LiteralPath (Join-Path $repo $file) -PathType Leaf)) {
        throw 'Run the installer from the full repository directory.'
    }
}

if ($existing) { Stop-ScheduledTask -InputObject $existing }
foreach ($file in @($worker, $patcher)) {
    $destination = Join-Path $installed $file
    New-Item -Path (Split-Path -Parent $destination) -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo $file) -Destination $destination -Force
}

$nodeArgument = $node.Replace("'", "''")
$workerArgument = (Join-Path $installed $worker).Replace("'", "''")
$arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -Command "& ''{0}'' ''{1}''; exit $LASTEXITCODE"' -f $nodeArgument, $workerArgument
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$action = New-ScheduledTaskAction -Execute $powershell -Argument $arguments
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
$principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Output 'Automatic patching enabled for this Windows user.'
