function Test-VbrLoopbackCertificate {
    param([string]$Expected)
    $global:MockVbrCalls += 'verify'
    if ($Expected -ne ('A'*64)) { return $false }
    if ($global:MockVbrScenario -eq 'changed' -and 'connect' -in $global:MockVbrCalls) { return $false }
    return ($global:MockVbrScenario -ne 'mismatch')
}
function Get-VBRSecurityOptions {
    [CmdletBinding()]param()
    $global:MockVbrCalls += 'security'
    if ($global:MockVbrScenario -eq 'securityError') { throw 'Access denied PRIVATE-DETAIL' }
    $hash = if ($global:MockVbrScenario -eq 'postMismatch') { 'B'*64 } else { 'A'*64 }
    @{Certificate=@{ThumbprintSha256=$hash}}
}
function Connect-VBRServer {
    [CmdletBinding()]param([string]$Server, [int]$Timeout,[switch]$ForceAcceptTlsCertificate)
    if ($ForceAcceptTlsCertificate) {
        $global:MockVbrCalls += 'retry'
        if ($Server -ne '127.0.0.1' -or $global:MockVbrScenario -eq 'retryError') { throw 'Certificate failed PRIVATE-DETAIL' }
        return
    }
    $global:MockVbrCalls += 'connect'
    if ($Server -notin 'localhost','127.0.0.1' -or $Timeout -notin 1..15) { throw 'Unexpected target or timeout' }
    if ($global:MockVbrScenario -in 'changed','retryError','postMismatch','autoTls') { throw 'The remote certificate was rejected PRIVATE-DETAIL' }
    if ($global:MockVbrScenario -eq 'deniedTls') { throw 'TLS: Access denied PRIVATE-DETAIL' }
    switch ($global:MockVbrScenario) {
        'tls' { throw 'TLS certificate PRIVATE-DETAIL' }
        'denied' { throw 'Access denied PRIVATE-DETAIL' }
        'timeout' { throw 'Timeout PRIVATE-DETAIL' }
    }
    Write-Host 'Banner'
    'Connected'
}
function Disconnect-VBRServer { $global:MockVbrCalls += 'disconnect'; 'Disconnected' }
function Get-VBRJob {
    $global:MockVbrCalls += 'jobs'
    if ($global:MockVbrScenario -eq 'jobs') { throw 'PRIVATE-DETAIL' }
    if ($global:MockVbrScenario -eq 'empty') { return }
    if ($global:MockVbrScenario -eq 'properties') {
        return [pscustomobject]@{Id='id2'; Name='Second'; Type='Backup'; LastResult='Warning'; LastState='Working'}
    }
    if ($global:MockVbrScenario -eq 'last') {
        return [pscustomobject]@{Id='id3'; Name='Third'; Type='Backup'}
    }
    if ($global:MockVbrScenario -eq 'partial') {
        [pscustomobject]@{Id='id4'; Name='Unavailable session'; Type='Backup'}
    }
    if ($global:MockVbrScenario -eq 'copies') {
        [pscustomobject]@{Id='copy1'; Name='Same name'; JobType='BackupSync'; LastResult='Warning'; LastState='Working'; IsScheduleEnabled=$false}
        [pscustomobject]@{Id='hv'; Name='Hyper-V'; JobType='Backup'; Platform='Hyper-V'; LastResult='Success'}
        [pscustomobject]@{Id='vi'; Name='vSphere'; JobType='Backup'; SourcePlatform='VMware'; LastResult='Success'}
        return
    }
    $job = [pscustomobject]@{Id=[guid]::Empty; Name='Test VM'; JobType='Backup'}
    $job | Add-Member ScriptMethod GetLastResult { 'Failed' }
    $job
}
function Get-VBRBackupCopyJob {
    $global:MockVbrCalls += 'copies'
    if ($global:MockVbrScenario -eq 'copyError') { throw 'PRIVATE-DETAIL' }
    if ($global:MockVbrScenario -eq 'copies') {
        [pscustomobject]@{Id='copy1'; Name='Same name'; Mode='Immediate'; IsEnabled=$true}
        [pscustomobject]@{Id='copy2'; Name='Same name'; Mode='Periodic'; Enabled=$false; LastResult='Failed'; LastState='Stopped'}
        [pscustomobject]@{Id='id3'; Name='No direct result'; IsEnabled=$true}
    }
}
function Get-VBRBackupRepository {
    $global:MockVbrCalls += 'repositories'
    if ($global:MockVbrScenario -eq 'repositories') { throw 'PRIVATE-DETAIL' }
    if ($global:MockVbrScenario -eq 'badSpace') {
        return [pscustomobject]@{Id='repo'; Name='Test'; CachedTotalSpace=400; CachedFreeSpace=-1}
    }
    if ($global:MockVbrScenario -eq 'properties') {
        $repo = [pscustomobject]@{Id='repo'; Name='Test'}
        $repo | Add-Member ScriptMethod GetContainer {
            [pscustomobject]@{CachedTotalSpace=[pscustomobject]@{InBytes=500}; CachedFreeSpace=[pscustomobject]@{InBytes=0}}
        }
        return $repo
    }
    [pscustomobject]@{Id='repo'; Name='Test'; CachedTotalSpace=400; CachedFreeSpace=100}
}
function Get-VBRSession {
    param($Job, [switch]$Last)
    if (!$Last -or $Job.Id -ne 'id3') { throw 'Wrong last session query' }
    [pscustomobject]@{State='Stopped'; Result='Failed'; CreationTime=(Get-Date)}
}
function Get-VBRInstalledLicense {
    $global:MockVbrCalls += 'license'
    if ($global:MockVbrScenario -eq 'license') { throw 'PRIVATE-DETAIL' }
    [pscustomobject]@{Status='Valid'; ExpirationDate=(Get-Date).AddDays(20)}
}
function Get-VBRBackupSession {
    param($Id)
    $global:MockVbrCalls += 'sessions'
    if ($Id) {
        if ($global:MockVbrScenario -eq 'noSessions') { throw 'PRIVATE-DETAIL' }
        foreach ($run in $Id) { [pscustomobject]@{Id=$run; Result='Warning'} }
        return
    }
    [pscustomobject]@{Id='session'; CreationTime=(Get-Date)}
}
function Get-VBRServer {
    $global:MockVbrCalls += 'servers'
    [pscustomobject]@{Type='VC'}
    [pscustomobject]@{Type='HvServer'}
}
function Find-VBRViEntity {
    param([switch]$VMsAndTemplates)
    if (!$VMsAndTemplates -or $global:MockVbrScenario -eq 'inventoryError') { throw 'PRIVATE-DETAIL' }
    foreach ($n in 'new','healthy','old','warn','off','template','damaged','ambiguous','unknown') {
        $power = switch ($n) { 'off' {'PoweredOff'} 'unknown' {'Unknown'} default {'PoweredOn'} }
        [pscustomobject]@{Type='Vm'; ConnHostId='vc'; Reference="vm-$n"; Name=$n; PowerState=$power; IsTemplate=($n -eq 'template')}
    }
}
function Find-VBRHvEntity {
    param([switch]$HostsAndVMs)
    if (!$HostsAndVMs) { throw 'Wrong parameters' }
    [pscustomobject]@{Type='Host'; Name='host'}
    [pscustomobject]@{Type='Vm'; Id='hv-1'; ObjectId='vm-hv'; Name='renamed'; PowerState='Running'}
    [pscustomobject]@{Type='Vm'; Id='hv-2'; Name='ambiguous'; PowerState='PoweredOn'}
}
function Get-VBRBackup {
    [pscustomobject]@{JobType='Backup'}
    [pscustomobject]@{JobType='Replica'}
}
function Get-VBRRestorePoint {
    param($Backup)
    if ($global:MockVbrScenario -eq 'pointsError' -or $Backup.Count -ne 1) { throw 'PRIVATE-DETAIL' }
    foreach ($n in 'healthy','warn','old','ambiguous','damaged','hv') {
        $days = if ($n -eq 'old') {100} else {1}
        [pscustomobject]@{Name=$n; ObjectId="vm-$n"; CreationTimeUtc=[datetime]::UtcNow.AddDays(-$days); JobRunId='run1'; IsCorrupted=($n -eq 'damaged')}
    }
    [pscustomobject]@{Name='healthy'; ObjectId='vm-healthy'; CreationTimeUtc=[datetime]::UtcNow.AddDays(-181); JobRunId='run2'}
    [pscustomobject]@{Name='new'; Type='Snapshot'; CreationTimeUtc=[datetime]::UtcNow}
}
function Get-VBRTaskSession {
    param($Session)
    $global:MockVbrCalls += 'tasks'
    if ($Session.Id -ne 'run1') { throw 'Incorrect session' }
    foreach ($n in 'healthy','warn','old','hv') {
        $status = if ($n -eq 'warn') {'Warning'} else {'Success'}
        [pscustomobject]@{Name=$n; Info=[pscustomobject]@{ObjectId="vm-$n"}; Status=$status}
    }
}
