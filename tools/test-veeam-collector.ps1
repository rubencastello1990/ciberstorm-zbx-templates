# Run in an isolated pwsh -NoProfile process. All Veeam calls use the fixture.
$ErrorActionPreference = 'Stop'
$collector = Join-Path $PSScriptRoot '../Veeam-v13/scripts/veeam-ps-metrics.ps1'
$fixture = Join-Path $PSScriptRoot 'fixtures/Veeam.Backup.PowerShell.psm1'
function Get-Module {
    param([string]$Name, [switch]$ListAvailable, $ErrorAction)
    if ($global:MockVbrScenario -eq 'missing') { return }
    if ($Name -eq 'Veeam.Backup.PowerShell') {
        [pscustomobject]@{ Name = $Name; Path = $fixture; Version = [version]'13.2.0.193' }
    }
}
function Get-Service { param($Name,$ErrorAction)
    if ($global:MockVbrScenario -eq 'serviceError') { throw 'PRIVATE-DETAIL' }
    if ($global:MockVbrScenario -in 'stopped','absent') {
        [pscustomobject]@{ Name='VeeamTransportSvc'; Status='Running'; StartType='Automatic' }
        if ($global:MockVbrScenario -eq 'stopped') {
            [pscustomobject]@{ Name='VeeamBackupSvc'; Status='Stopped'; StartType='Automatic' }
        }
        return
    }
    [pscustomobject]@{ Name = 'VeeamBackupSvc'; Status = 'Running'; StartType='Automatic' }
}
function Get-PSSnapin { param([switch]$Registered,$ErrorAction) }
function Test-Path { param($Path) return $false }
function Assert-True ($condition, $message) {
    if (!$condition) { throw $message }
}
function Read-Metrics ([string]$scenario, [switch]$Sessions) {
    $global:MockVbrScenario = $scenario
    $global:MockVbrCalls = @()
    $lines = @(& $collector -CollectSessions:$Sessions)
    Assert-True ($lines.Count -eq 1) "Unexpected output for $scenario"
    Assert-True ($lines[0] -notmatch 'PRIVATE-DETAIL') 'Exception leaked into JSON'
    $result = $lines[0] | ConvertFrom-Json
    if ($scenario -ne 'serviceError') {
        Assert-True ($result.summary.veeam_services_running -eq 1) 'Lost Windows service status'
    }
    return $result
}

if ($PSVersionTable.PSVersion.Major -eq 5) {
    $r = Read-Metrics normal
    Assert-True (($global:MockVbrCalls -join ',') -eq 'license,jobs,repositories') 'Legacy path failed'
    Assert-True ($r.summary.jobs_failed -eq 1) 'Lost legacy job result'
    $r = & $collector -Vbr13 | ConvertFrom-Json
    Assert-True ($r.errors[0].area -eq 'runtime') 'Failed to reject 5.1 for VBR 13.2'
    Write-Output 'OK: Windows PowerShell legacy and wrong runtime (simulated)'
    return
}
$r = Read-Metrics normal
Assert-True (($global:MockVbrCalls -join ',') -eq 'connect,license,jobs,copies,repositories,disconnect') 'Unexpected call order or missing explicit session'
Assert-True ($r.error -eq '' -and $r.veeam.powershell.connected) 'Expected a successful collection'
Assert-True ($r.summary.jobs_failed -eq 1 -and $r.jobs.data[0].name -eq 'Test VM') 'Lost job result'
Assert-True ($r.repositories.data[0].freePercent -eq 25) 'Wrong repository capacity'
Assert-True ($r.license.daysRemaining -eq 20) 'Wrong license date'
$r = Read-Metrics copies
Assert-True ($r.summary.jobs_total -eq 5 -and $r.summary.jobs_warning -eq 1 -and $r.summary.jobs_failed -eq 2) 'Copy IDs or results lost'
$copies = @($r.jobs.data | Where-Object type -eq 'BackupCopy')
Assert-True ($copies.Count -eq 3 -and $copies[0].isEnabled -and !$copies[1].isEnabled -and $copies[0].lastState -eq 'Working') 'Copy flags or state lost'
Assert-True ($r.jobs.data[1].platform -eq 'HyperV' -and $r.jobs.data[2].platform -eq 'VMware') 'Platform lost'
$r = Read-Metrics copyError
Assert-True ($r.jobs.partial -and $r.jobs.data.Count -eq 1 -and $null -eq $r.summary.jobs_total -and $r.errors[0].area -eq 'backup_copy') 'Partial copy inventory not protected'
foreach ($scenario in 'stopped','absent') {
    $r = Read-Metrics $scenario
    Assert-True ($r.services.backupStatus -in 'Stopped','Missing' -and !$global:MockVbrCalls.Count -and $null -eq $r.jobs.data) 'Backup service failure masked'
}
$r = Read-Metrics serviceError
Assert-True ($null -eq $r.summary.veeam_services_running -and $null -eq $r.services.data -and $r.summary.jobs_total -eq 1) 'Failed service query returned a false zero'
$r = Read-Metrics missing
Assert-True ($r.errors[0].area -eq 'module' -and !$r.veeam.powershell.loaded -and !$global:MockVbrCalls.Count) 'Missing module not handled'
$r = Read-Metrics properties
Assert-True ($r.summary.jobs_warning -eq 1 -and $r.jobs.data[0].lastState -eq 'Working') 'VBRJob properties lost'
Assert-True ($r.repositories.data[0].freePercent -eq 0 -and $r.repositories.data[0].totalBytes -eq 500) 'Lost byte quantities'
$r = Read-Metrics badSpace
Assert-True ($null -eq $r.repositories.data[0].freePercent -and $null -eq $r.repositories.data[0].freeBytes) 'Invalid capacity accepted'
$r = Read-Metrics last
Assert-True ($r.summary.jobs_failed -eq 1 -and $r.jobs.data[0].lastStartTime) 'Missing last session fallback'
$r = Read-Metrics partial
Assert-True ($r.summary.jobs_total -eq 2 -and $null -eq $r.summary.jobs_failed -and $null -eq $r.jobs.data[0].lastResult -and $r.jobs.data[1].lastResult -eq 'Failed') 'Partial session failure hid other jobs'
$r = Read-Metrics empty -Sessions
Assert-True ($r.jobs.data.Count -eq 0 -and $r.summary.jobs_total -eq 0) 'Valid empty inventory lost'
Assert-True ($r.sessions.data.Count -eq 1) 'Missing optional session'
foreach ($scenario in 'tls','denied','timeout') {
    $r = Read-Metrics $scenario
    Assert-True (($global:MockVbrCalls -join ',') -eq 'connect') 'Read attempted without a session'
    Assert-True (!$r.veeam.powershell.connected -and $r.error -match "\[connect\].*$scenario") 'Wrong connection diagnostic'
    Assert-True ($null -eq $r.jobs.data -and $null -eq $r.repositories.data -and $null -eq $r.summary.jobs_total -and $null -eq $r.license.daysRemaining) 'False healthy measurements'
}
foreach ($area in 'jobs','repositories','license') {
    $r = Read-Metrics $area
    Assert-True ($r.errors[0].area -eq $area -and $global:MockVbrCalls[-1] -eq 'disconnect') 'Partial failure not handled'
    Assert-True (($null -eq $r.summary.jobs_total) -eq ($area -eq 'jobs')) 'Wrong jobs availability'
    Assert-True (($null -eq $r.repositories.data) -eq ($area -eq 'repositories')) 'Wrong repositories availability'
    Assert-True (($null -eq $r.license.daysRemaining) -eq ($area -eq 'license')) 'Wrong license availability'
}
function Read-VmInventory ($scenario) {
    $global:MockVbrScenario = $scenario
    $global:MockVbrCalls = @()
    $lines = @(& $collector -Vbr13 -Inventory)
    Assert-True ($lines.Count -eq 1 -and $lines[0] -notmatch 'PRIVATE-DETAIL') 'Unsafe inventory output'
    return ($lines[0] | ConvertFrom-Json)
}
$r = Read-VmInventory normal
Assert-True (!$r.error -and ($global:MockVbrCalls -join ',') -eq 'connect,servers,sessions,tasks,disconnect') "Inventory isolation or session reuse failed: $($r.error)"
$byName = @{}
foreach ($vm in $r.inventory.data) { $byName[$vm.name] = $vm }
Assert-True (!$byName.off -and !$byName.template -and !$byName.host -and $byName.unknown.powerUnknown) 'Unexpected power or template state'
Assert-True ($byName.new.known -and $null -eq $byName.new.last -and $null -eq $byName.damaged.last) 'Invalid points counted'
Assert-True ($byName.warn.warning -and $false -eq $byName.healthy.warning -and $false -eq $byName.renamed.warning) 'Task warning leaked across VMs'
Assert-True ($byName.old.last -lt $r.inventory.sampled - 90*86400 -and $byName.healthy.last -gt $r.inventory.sampled - 2*86400) 'Latest point selection failed'
Assert-True (@($r.inventory.data | Where-Object { $_.name -eq 'ambiguous' -and !$_.known }).Count -eq 2) 'Ambiguous name matched'
foreach ($case in 'pointsError','inventoryError','denied','stopped') {
    $r = Read-VmInventory $case
    Assert-True ($null -eq $r.inventory -and $r.error) "Unsafe inventory after $case"
}
$r = Read-VmInventory noSessions
Assert-True ($r.error -and $null -eq ($r.inventory.data | Where-Object name -eq 'warn').warning) 'Unavailable tasks treated as successful'
function Read-Pinned([string]$Scenario,[switch]$Inventory) {
    $global:MockVbrScenario=$Scenario
    $global:MockVbrCalls=@()
    $lines=@(& $collector -Vbr13 -TrustSha256 ('A'*64) -Inventory:$Inventory)
    Assert-True ($lines.Count -eq 1 -and $lines[0] -notmatch 'PRIVATE-DETAIL|A{64}') 'Sensitive fields in JSON'
    $lines[0] | ConvertFrom-Json
}
$r=Read-Pinned normal
Assert-True ($r.veeam.powershell.tls_mode -eq 'pinned' -and ($global:MockVbrCalls -join ',') -eq 'verify,connect,security,license,jobs,copies,repositories,disconnect') 'Unnecessary TLS retry'
foreach ($inv in $true,$false) {
    $r=Read-Pinned autoTls -Inventory:$inv
    Assert-True (!$r.error -and ($global:MockVbrCalls -join ',') -match '^verify,connect,verify,retry,security,(servers|license),.*disconnect$') 'Missing verified TLS retry'
    if (!$inv) { Assert-True ($r.veeam.powershell.connected -and $r.veeam.powershell.tls_mode -eq 'pinned-retry') 'False connection result' }
    else { Assert-True ($null -ne $r.inventory.data) 'Inventory not collected' }
}
$expect=@{
    mismatch='verify'; changed='verify,connect,verify'; denied='verify,connect'; deniedTls='verify,connect'
    timeout='verify,connect'; retryError='verify,connect,verify,retry'
    securityError='verify,connect,security,disconnect'; postMismatch='verify,connect,verify,retry,security,disconnect'
}
foreach ($case in $expect.Keys) {
    $r=Read-Pinned $case
    Assert-True (($global:MockVbrCalls -join ',') -eq $expect[$case]) "Unexpected calls in $case"
    Assert-True ($r.error -and !$r.veeam.powershell.connected -and $null -eq $r.jobs.data -and $null -eq $r.summary.jobs_total) "Unsafe metrics in $case"
    $r=Read-Pinned $case -Inventory
    Assert-True ($r.error -and $null -eq $r.inventory -and ($global:MockVbrCalls -join ',') -eq $expect[$case]) "Unsafe inventory in $case"
}
Write-Output 'OK: VBR 13.2 metrics, inventory and certificate validation (simulated)'
