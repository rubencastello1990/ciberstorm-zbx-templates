function Connect-VBRServer {
    [CmdletBinding()]param([string]$Server, [int]$Timeout)
    $global:MockVbrCalls += 'connect'
    if ($Server -ne 'localhost' -or $Timeout -notin 1..15) { throw 'Unexpected target or timeout' }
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
    $global:MockVbrCalls += 'sessions'
    [pscustomobject]@{Id='session'; CreationTime=(Get-Date)}
}
