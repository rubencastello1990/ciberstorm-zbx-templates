# Windows-only simulation. No writes to service configuration or certificate stores.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\Veeam-v13\Install-VeeamZabbix.ps1')
function Assert-Case ($ok,[string]$why) { if (!$ok) { throw $why } }
function Expect-Error ([scriptblock]$block,[string]$expected) {
    try { & $block | Out-Null } catch { if ($_ -match $expected) { return }; throw }
    throw "Expected error: $expected"
}
$work = Join-Path ([IO.Path]::GetTempPath()) ('cs-veeam-'+[guid]::NewGuid().ToString('N'))
$bin = Join-Path $work 'Zabbix Agent 2'
$cfg = Join-Path $work 'Config [A]'
$inc = Join-Path $cfg 'conf.d'
$main = Join-Path $cfg 'servidor.conf'
$exe = Join-Path $bin 'zabbix_agent2.exe'
$classic = Join-Path $bin 'zabbix_agentd.exe'
$pw = Join-Path $bin 'pwsh.exe'
$file = Join-Path $inc 'veeam-powershell.conf'
function Write-Fixture($path,[string]$data) { [IO.File]::WriteAllText($path,$data,$Utf8) }
function Snapshot-Files {
    (Get-ChildItem -LiteralPath $work -Recurse -Force | ForEach-Object {
        if ($_.PSIsContainer) { $_.FullName }
        else { "$($_.FullName):$($_.LastWriteTimeUtc.Ticks):$((Get-FileHash -LiteralPath $_.FullName).Hash)" }
    }) -join ';'
}
# Only the disposable fixtures are touched. Mocks must never start a real service.
function New-BackupDirectory {
    $b=Join-Path $work ([guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($b) | Out-Null
    $b
}
function Test-AgentConfig($Agent) { if ($script:invalid) { throw 'invalid config' } }
function Restart-SelectedAgent($Agent) {
    $script:restarts++
    if ($script:failFirst) { $script:failFirst=$false; throw 'restart failure' }
}
function Confirm-LocalCertificate($Plan) { if ($script:invalidPin) { throw 'TLS mismatch' } }
function Test-ProtectedPath { param($Path) }
function Install-PowerShellPackage { throw 'unexpected MSI' }
function Get-CimInstance { param($ClassName,$Property) $script:services }
function Get-Module { param($Name,[switch]$ListAvailable) [pscustomobject]@{Version='13.2';Path='fixture'} }
function Get-RuntimeInfo { param($Path) [pscustomobject]@{Ready=$true;Path=$pw;Version='7.6.10'} }
try {
    [IO.Directory]::CreateDirectory($bin) | Out-Null
    [IO.Directory]::CreateDirectory($inc) | Out-Null
    foreach ($path in $exe,$classic,$pw) { Write-Fixture $path '' }
    Write-Fixture $main "Hostname=Test`r`nInclude=conf.d\*.conf`r`n"
    $confClassic = [IO.Path]::ChangeExtension($classic,'conf')
    Write-Fixture $confClassic '# classic'
    $svc = [pscustomobject]@{Name='Zabbix Agent 2 [pilot]';State='Running';StartName='LocalSystem';PathName="`"$exe`" --config=`"$main`" -m"}
    $svcClassic = [pscustomobject]@{Name='Classic';State='Running';StartName='LocalSystem';PathName="`"$classic`""}
    $vbrSvc = [pscustomobject]@{Name='VeeamBackupSvc';State='Running';PathName=''}
    $script:services = @($svc,$svcClassic,$vbrSvc)
    $all = @(Get-AgentInstances $services)
    Assert-Case ($all.Count -eq 2) 'Service enumeration'
    Expect-Error { Select-AgentInstance $all '' } 'varios agentes'
    Expect-Error { Select-AgentInstance @() '' } 'No se encuentra'
    $a=Select-AgentInstance $all $svc.Name
    Assert-Case ($a.Config -eq $main -and $a.Exe -eq $exe) 'Agent 2 --config='
    $c=Select-AgentInstance $all 'Classic'
    Assert-Case ($c.Config -eq $confClassic) 'Default configuration'
    $cp=New-AgentPlan $c $pw
    Assert-Case ($cp.Changes.Count -eq 1 -and $cp.Changes[0].Text.Contains('veeam.ps.inventory')) 'Main fallback'
    $svc.PathName = "`"$exe`" -c `"$main`""
    $a=Select-AgentInstance @(Get-AgentInstances $services) $svc.Name
    Assert-Case ($a.Config -eq $main) 'Agent 2 -c'
    $ServiceName=$svc.Name; $CheckOnly=$true
    $snapshot = Snapshot-Files
    Invoke-VeeamSetup
    & { $TrustSha256='F'*64; Invoke-VeeamSetup }
    $after=Snapshot-Files
    if ($after -cne $snapshot) { Compare-Object ($snapshot -split ';') ($after -split ';') | Format-List }
    Assert-Case ($after -ceq $snapshot) 'CheckOnly wrote files'
    $origCollector=$Collector
    $Collector=$exe
    Expect-Error { Invoke-VeeamSetup } 'SHA256'
    $Collector=$origCollector
    $CheckOnly=$false
    $p=New-AgentPlan $a $pw
    Assert-Case ($p.Changes.Count -eq 2 -and $p.Files.Contains($file)) 'Include target'
    $script:invalid=$true
    Expect-Error { Save-AgentPlan $a $p $true } 'invalid config'
    Assert-Case (![IO.File]::Exists($file) -and ![IO.File]::Exists($p.Destination) -and ![IO.File]::ReadAllText($main).Contains('Timeout')) 'Rollback failed'
    $script:invalid=$false; $script:restarts=0
    Save-AgentPlan $a $p $true
    Assert-Case ($script:restarts -eq 1 -and (Get-FileHash -LiteralPath $p.Destination).Hash -eq $CollectorHash) 'Fresh installation'
    $p=New-AgentPlan $a $pw
    Assert-Case ($p.Changes.Count -eq 0) 'Reinstallation is not idempotent'
    Save-AgentPlan $a $p $false
    Assert-Case ($script:restarts -eq 1) 'Redundant restart'
    $trusted=New-AgentPlan $a $pw '' ('F'*64)
    Assert-Case ($trusted.Changes.Count -eq 1 -and $trusted.Changes[0].Path -eq $file) 'Migration from unpinned 0.4.1 modified unexpected files'
    Assert-Case (($trusted.Files[$file].Text -split '-TrustSha256 F{64}').Count -eq 3) 'Both keys need the same SHA256'
    $script:invalidPin=$true
    Expect-Error { Save-AgentPlan $a $trusted $false } 'TLS mismatch'
    Assert-Case (![IO.File]::ReadAllText($file).Contains('TrustSha256') -and $script:restarts -eq 1) 'Mismatch should roll back before restart'
    $script:invalidPin=$false
    Write-Fixture $file $trusted.Files[$file].Text
    $again=New-AgentPlan $a $pw
    Assert-Case ($again.Pin -eq ('F'*64) -and $again.Changes.Count -eq 0) 'Lost pin during upgrade'
    $different = $trusted.Files[$file].Text.Replace('-Inventory -TrustSha256 '+('F'*64),'-Inventory -TrustSha256 '+('B'*64))
    Write-Fixture $file $different
    Expect-Error { New-AgentPlan $a $pw } 'huellas TLS diferentes'
    $oldScript=Join-Path $cfg 'old scripts\veeam-ps-metrics.ps1'
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($oldScript)) | Out-Null
    Write-Fixture $oldScript 'legacy'
    $old = "# keep`r`nUserParameter=veeam.ps.metrics,powershell.exe -File `"$oldScript`"`r`nUserParameter=other,echo safe`r`n"
    Write-Fixture $file $old
    $nested = Join-Path $cfg 'options.ini'
    Write-Fixture $nested "  Timeout = 3`r`n"
    Write-Fixture $main "Include=conf.d\*.conf`r`nInclude=$nested`r`n"
    $p=New-AgentPlan $a $pw
    Assert-Case ($p.Destination -eq $oldScript -and $p.Files[$nested].Text -ceq "Timeout=30`r`n") 'Reuse absolute path or timeout'
    Assert-Case ($p.Files[$file].Text.Contains('UserParameter=other,echo safe') -and !$p.Files[$file].Text.Contains('powershell.exe')) 'Legacy upgrade'
    $script:failFirst=$true
    Expect-Error { Save-AgentPlan $a $p $true } 'restart failure'
    Assert-Case ([IO.File]::ReadAllText($file) -ceq $old -and [IO.File]::ReadAllText($oldScript) -ceq 'legacy' -and $script:restarts -eq 3) 'Recovery after restart failure'
    Save-AgentPlan $a $p $true
    Assert-Case ((New-AgentPlan $a $pw).Changes.Count -eq 0) 'Upgrade not stable'
    Write-Fixture $main "Include=conf.d\*.conf`nUserParameter=veeam.ps.metrics,other"
    Expect-Error { New-AgentPlan $a $pw } 'duplicada'
    Write-Fixture $main "Include=$main"
    Expect-Error { New-AgentPlan $a $pw } 'circular'
    Write-Fixture $main "Include=missing\*.conf"
    Expect-Error { New-AgentPlan $a $pw } 'Include'
    $inc2=Join-Path $cfg 'second'
    [IO.Directory]::CreateDirectory($inc2) | Out-Null
    [IO.File]::Delete($file)
    Write-Fixture $main "Include=conf.d\*.conf`nInclude=second\*.conf"
    Expect-Error { New-AgentPlan $a $pw } 'IncludeDirectory'
    Assert-Case ((New-AgentPlan $a $pw $inc2).Files.Contains((Join-Path $inc2 'veeam-powershell.conf'))) 'Directory override'
    Expect-Error { New-AgentPlan $a $pw $bin } 'no esta incluida'
    Write-Fixture $main "Timeout=12`nTimeout=30"
    Expect-Error { New-AgentPlan $a $pw } 'repetido'
    Assert-Case ((Get-CertHash @{RawData=[byte[]](97,98,99)}) -eq 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD') 'SHA-256'
    Assert-Case (!(Test-ServiceResults $a @{Server='127.0.0.1';TLSAccept='psk'})) 'Unexpected plaintext check'
    Assert-Case (!(Test-ServiceResults $a @{Server='192.0.2.1'})) 'Unexpected localhost check'
    & {
        function Test-Path { param($LiteralPath) $true }
        function Get-ChildItem { param($LiteralPath) $script:mockCertificate }
        $script:mockCertificate = [pscustomobject]@{RawData=[byte[]](97,98,99);NotBefore=(Get-Date).AddDays(-1);NotAfter=(Get-Date).AddDays(1);Subject='CN=Veeam Backup Server Certificate';HasPrivateKey=$true}
        $pin = Get-CertHash $script:mockCertificate
        Assert-Case ((Resolve-InstallerPin '' '' '') -eq $pin) 'Local default VBR certificate'
        $script:mockCertificate.HasPrivateKey=$false
        Assert-Case (!(Find-MachinePin)) 'Accepted a public certificate with no local key'
        $script:mockCertificate.HasPrivateKey=$true
        $script:mockCertificate.NotAfter=(Get-Date).AddMinutes(-1)
        Assert-Case (!(Find-MachinePin)) 'Accepted an expired certificate'
        Assert-Case ((Resolve-InstallerPin '' '' ('f'*64)) -ceq ('F'*64)) 'Native discovery'
        Assert-Case ((Resolve-InstallerPin $pin '' '') -eq $pin) 'Lost installed fingerprint'
        Assert-Case ((Resolve-InstallerPin $pin ('B'*64) '') -eq ('B'*64)) 'Explicit renewal ignored'
        Expect-Error { Resolve-InstallerPin '' 'not-a-pin' '' } 'incorrecta'
    }
    & {
        function Get-NetTCPConnection { param($LocalPort,$State,$ErrorAction) [pscustomobject]@{LocalAddress='127.0.0.1';OwningProcess=1234} }
        function Get-CimInstance { param($ClassName) [pscustomobject]@{Name=$a.Name;ProcessId=1234} }
        function Read-AgentValue($Port,$Key) {
            $script:probes += $Key
            if ($Port -ne 10500) { throw 'Wrong port' }
            if ($Key -eq 'veeam.ps.inventory') { return @{script_version=$Release;inventory=@{sampled=123;data=@()};error=''} }
            @{script_version=$Release;veeam=@{powershell=@{connected=$true}};jobs=@{data=@()};repositories=@{data=@()};error=''}
        }
        $script:probes=@()
        Assert-Case (Test-ServiceResults $a @{Server='127.0.0.1';ListenPort=10500}) 'Service tests'
        Assert-Case (($script:probes -join ',') -eq 'veeam.ps.metrics,veeam.ps.inventory') 'Missing service test'
    }
    Write-Output 'OK: Windows installer simulation, discovery, CheckOnly, recovery, upgrade, TLS and idempotence'
} finally {
    if ([IO.Directory]::Exists($work) -and [IO.Path]::GetDirectoryName($work).TrimEnd('\') -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($work) -match '^cs-veeam-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
