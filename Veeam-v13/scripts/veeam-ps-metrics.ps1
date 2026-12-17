param(
    [int] $RecentSessionDays = 7,
    [int] $MaxSessions = 100,
    [switch] $CollectSessions,
    [switch] $Vbr13,
    [switch] $Inventory,
    [switch] $CheckCertificate,
    [ValidatePattern('\A[0-9A-Fa-f]{64}\z')][string] $TrustSha256
)

$ErrorActionPreference = "Stop"
$WarningPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"

function Get-CollectorFailure {
    param([System.Management.Automation.ErrorRecord] $Failure)

    # Do not publish exception text, paths or account names in Zabbix events.
    $detail = $Failure.Exception.ToString()
    switch -Regex ($detail) {
        'certificate|certificado|TLS|SSL|trust relationship' { return 'TLS: VBR did not establish a trusted local connection. Check the agent log and run the 0.4.2 installer from a trusted VBR account.' }
        'access denied|access is denied|unauthorized|authentication|logon|acceso denegado|permission|privilege|MFA' { return 'Access denied: check the service identity, authentication and Veeam role.' }
        'timeout|timed out|tiempo de espera' { return 'Timeout: check the Veeam service and connection.' }
        'noninteractive|non-interactive' { return 'Interactive prompt blocked: check TLS trust and authentication for the service identity.' }
        default { return "Operation failed ($($Failure.Exception.GetType().Name)). Check the local Veeam logs." }
    }
}

function New-OrderedMap {
    [ordered]@{}
}

function Add-CollectorError {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Area,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    $script:Result.errors += [ordered]@{
        area = $Area
        message = $Message
    }
}

function Get-PropertyValue {
    param(
        [object] $InputObject,
        [string[]] $Names,
        [object] $Default = $null
    )

    if ($null -eq $InputObject) {
        return $Default
    }

    foreach ($name in $Names) {
        $property = $InputObject.PSObject.Properties[$name]
        if ($null -ne $property -and $null -ne $property.Value) {
            return $property.Value
        }
    }

    return $Default
}

function Invoke-ObjectMethod {
    param(
        [object] $InputObject,
        [string[]] $Names,
        [object] $Default = $null
    )

    if ($null -eq $InputObject) {
        return $Default
    }

    foreach ($name in $Names) {
        try {
            $method = $InputObject.PSObject.Methods[$name]
            if ($null -ne $method) {
                return $InputObject.$name()
            }
        }
        catch {
            return $Default
        }
    }

    return $Default
}

function Convert-ToIsoUtc {
    param([object] $Value)

    if ($null -eq $Value) {
        return $null
    }

    try {
        return ([datetime] $Value).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    }
    catch {
        return [string] $Value
    }
}

function Convert-ToBoolean {
    param([object] $Value, [bool] $Default = $false)

    if ($null -eq $Value) {
        return $Default
    }

    if ($Value -is [bool]) {
        return $Value
    }

    $text = ([string] $Value).Trim()
    if ($text -match '^(true|yes|enabled|1)$') {
        return $true
    }
    if ($text -match '^(false|no|disabled|0)$') {
        return $false
    }

    return $Default
}

function Convert-ToInt64OrNull {
    param([object] $Value)

    if ($null -eq $Value) {
        return $null
    }

    try {
        return [int64] $Value
    }
    catch {
        return $null
    }
}

function Convert-ToDoubleOrNull {
    param([object] $Value)

    if ($null -eq $Value) {
        return $null
    }

    try {
        return [double] $Value
    }
    catch {
        return $null
    }
}

function Get-CommandIfAvailable {
    param([string] $Name)

    Get-Command -Name $Name -ErrorAction SilentlyContinue
}

function Get-VeeamBackupVersion {
    $registryPaths = @(
        "HKLM:\SOFTWARE\Veeam\Veeam Backup and Replication",
        "HKLM:\SOFTWARE\WOW6432Node\Veeam\Veeam Backup and Replication"
    )

    foreach ($path in $registryPaths) {
        try {
            if (Test-Path $path) {
                $item = Get-ItemProperty -Path $path
                return [ordered]@{
                    version = [string] (Get-PropertyValue $item @("Version", "ProductVersion", "CoreVersion") "")
                    install_path = [string] (Get-PropertyValue $item @("InstallDir", "InstallationPath", "ProgramFiles") "")
                }
            }
        }
        catch {
            Add-CollectorError -Area "version" -Message $_.Exception.Message
        }
    }

    return [ordered]@{
        version = ""
        install_path = ""
    }
}

function Import-LegacyVeeamPowerShell {
    $loaded = $false
    $loadedFrom = @()

    if (Get-Command -Name Get-PSSnapin -ErrorAction SilentlyContinue) {
        try {
            $snapins = Get-PSSnapin -Registered -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like "*Veeam*" }

            foreach ($snapin in @($snapins)) {
                try {
                    Add-PSSnapin -Name $snapin.Name -ErrorAction Stop | Out-Null
                    $loaded = $true
                    $loadedFrom += "snapin:$($snapin.Name)"
                }
                catch {
                    Add-CollectorError -Area "powershell" -Message ("Failed to load snap-in {0}: {1}" -f $snapin.Name, $_.Exception.Message)
                }
            }
        }
        catch {
            Add-CollectorError -Area "powershell" -Message $_.Exception.Message
        }
    }

    try {
        $moduleNames = @(
            "Veeam.Backup.PowerShell",
            "VeeamPSSnapIn"
        )

        foreach ($moduleName in $moduleNames) {
            $module = Get-Module -ListAvailable -Name $moduleName -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -eq $module) {
                continue
            }

            try {
                Import-Module -Name $module.Path -ErrorAction Stop -WarningAction SilentlyContinue | Out-Null
                $loaded = $true
                $loadedFrom += "module:$($module.Name)"
            }
            catch {
                Add-CollectorError -Area "powershell" -Message ("Failed to load module {0}: {1}" -f $module.Name, $_.Exception.Message)
            }
        }
    }
    catch {
        Add-CollectorError -Area "powershell" -Message $_.Exception.Message
    }

    if (-not (Get-CommandIfAvailable "Get-VBRJob")) {
        Add-CollectorError -Area "powershell" -Message "Get-VBRJob is not available. Run the script on the Veeam Backup & Replication server with the Veeam PowerShell snap-in/module installed."
    }

    return [ordered]@{
        loaded = $loaded
        loaded_from = @($loadedFrom)
        get_vbr_job_available = [bool] (Get-CommandIfAvailable "Get-VBRJob")
    }
}

# VBR 13.2 does not take a fingerprint argument. Check the loopback
# certificate independently before allowing the noninteractive TLS retry.
# The port is fixed in production. Tests use an ephemeral loopback listener.
function Test-VbrLoopbackCertificate {
    param([string]$Expected,[int]$Port=443)
    if ($Expected -notmatch '\A[0-9a-f]{64}\z') { return $false }
    $tcp = [Net.Sockets.TcpClient]::new()
    $tls = $null
    try {
        $tcp.ReceiveTimeout = 3000
        $tcp.SendTimeout = 3000
        if (!$tcp.ConnectAsync([Net.IPAddress]::Loopback,$Port).Wait(2000)) { return $false }
        $validate = {
            param($sender,$leaf,$chain,$errors)
            if (!$leaf) { return $false }
            $now = [DateTime]::UtcNow
            return ($leaf.NotBefore.ToUniversalTime() -le $now -and $leaf.NotAfter.ToUniversalTime() -gt $now -and
                $leaf.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256) -eq $Expected)
        }.GetNewClosure()
        $tls = [Net.Security.SslStream]::new($tcp.GetStream(),$false,[Net.Security.RemoteCertificateValidationCallback]$validate)
        $tls.AuthenticateAsClient('127.0.0.1')
        return $tls.IsAuthenticated -and $tls.IsEncrypted
    }
    catch { return $false }
    finally {
        if ($tls) { $tls.Dispose() }
        $tcp.Dispose()
    }
}

function Invoke-Vbr13Collection {
    $psInfo = $script:Result.veeam.powershell
    if (!$script:Result.powershell.is_64bit -or $PSVersionTable.PSVersion -lt [version]'7.6.3') {
        Add-CollectorError 'runtime' 'VBR 13.2 requires PowerShell 7 x64 (7.6.3 baseline). Check the pwsh.exe UserParameter.'
        return
    }

    try {
        $module = Get-Module -ListAvailable -Name Veeam.Backup.PowerShell -ErrorAction Stop |
            Sort-Object Version -Descending | Select-Object -First 1
        $path = $module.Path
        if (!$path -and $env:ProgramFiles) {
            # An agent started before the console upgrade can have a stale PSModulePath.
            $manifest = Join-Path $env:ProgramFiles 'Veeam\Backup and Replication\Console\Veeam.Backup.PowerShell\Veeam.Backup.PowerShell.psd1'
            if (Test-Path -LiteralPath $manifest -PathType Leaf) { $path = $manifest }
        }
        if (!$path) {
            Add-CollectorError 'module' 'Veeam.Backup.PowerShell missing. Check the matching VBR console and PSModulePath for the agent.'
            return
        }
        Import-Module -Name $path -Scope Local -DisableNameChecking -ErrorAction Stop | Out-Null
        $psInfo.loaded = $true
        $psInfo.loaded_from = @('module:Veeam.Backup.PowerShell')
        $psInfo.get_vbr_job_available = [bool](Get-CommandIfAvailable 'Get-VBRJob')
        foreach ($cmd in 'Get-VBRJob','Connect-VBRServer','Disconnect-VBRServer') {
            if (!(Get-CommandIfAvailable $cmd)) {
                Add-CollectorError 'module' "Missing $cmd. Check the Veeam console version."
                return
            }
        }
    }
    catch {
        Add-CollectorError 'module' ("Cannot load Veeam.Backup.PowerShell. " + (Get-CollectorFailure $_))
        return
    }

    $opened = $false
    $psInfo.tls_mode = 'native'
    try {
        $server = 'localhost'
        if ($TrustSha256) {
            # Use the same literal loopback address for the check and VBR.
            $server = '127.0.0.1'
            $psInfo.tls_mode = 'pinned'
            if (!(Test-VbrLoopbackCertificate $TrustSha256)) {
                Add-CollectorError 'connect' 'TLS: cannot verify local VBR on 127.0.0.1:443. Check availability, validity and SHA256. No certificate accepted.'
                return
            }
        }
        try {
            try {
                Connect-VBRServer -Server $server -Timeout 10 -ErrorAction Stop | Out-Null
            }
            catch {
                # Stack traces also contain parameter names such as timeout.
                $messages = for ($ex = $_.Exception; $ex; $ex = $ex.InnerException) { $ex.Message }
                $reason = $messages -join ' '
                if (!$TrustSha256 -or $_.Exception.ToString() -notmatch 'certificate|certificado|SSL|TLS|trust relationship' -or
                    $reason -match 'access denied|unauthorized|acceso denegado|MFA|logon failure|timeout|timed out|tiempo de espera') { throw }
                if (!(Get-Command Connect-VBRServer -ErrorAction Stop).Parameters.ContainsKey('ForceAcceptTlsCertificate')) { throw }
                # This switch takes no hash. Check again immediately before the
                # single retry. Never enable it for an arbitrary host or error.
                if (!(Test-VbrLoopbackCertificate $TrustSha256)) {
                    Add-CollectorError 'connect' 'TLS: certificate recheck failed. No retry.'
                    return
                }
                $psInfo.tls_mode = 'pinned-retry'
                Connect-VBRServer -Server '127.0.0.1' -Timeout 10 -ForceAcceptTlsCertificate -ErrorAction Stop | Out-Null
            }
            $opened = $true
            if ($TrustSha256) {
                $reported = (Get-VBRSecurityOptions -ErrorAction Stop).Certificate.ThumbprintSha256
                if (!$reported -or ([string]$reported).Trim() -ne $TrustSha256) {
                    Add-CollectorError 'connect' 'TLS: VBR reported a different or missing SHA256. Collection stopped.'
                    return
                }
            }
            $psInfo.connected = $true
        }
        catch {
            Add-CollectorError 'connect' ("Connect-VBRServer or security check failed. " + (Get-CollectorFailure $_))
            return
        }
        if ($Inventory) { Get-VeeamVmInventory }
        else { Invoke-VeeamQueries }
    }
    finally {
        if ($opened) {
            try { Disconnect-VBRServer -ErrorAction Stop | Out-Null }
            catch { Add-CollectorError 'disconnect' (Get-CollectorFailure $_) }
        }
    }
}

function Invoke-VeeamQueries {
    Get-VeeamLicense
    Get-VeeamJobs
    Get-VeeamRepositories
    if ($CollectSessions) { Get-VeeamSessions }
}

# The inventory runs in its own agent process. Never enumerate restore points
# from the five-minute job poll. No client names are used as Zabbix keys.
function Get-VmInventoryId {
    param($Vm, $Platform)
    $source = [string]$Vm.Id
    if ($Vm.ConnHostId -and $Vm.Reference) { $source = "$($Vm.ConnHostId)_$($Vm.Reference)" }
    if (!$source) { throw 'VM identifier unavailable' }
    $bytes = [Text.Encoding]::UTF8.GetBytes("$Platform|$source".ToLowerInvariant())
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function Get-VmTaskWarning {
    param($Point, $Tasks)
    $objectId = [string]$Point.ObjectId
    $exact = @()
    $byName = @()
    foreach ($task in $Tasks) {
        $taskId = [string](Get-PropertyValue $task @('ObjectId') $task.Info.ObjectId)
        if ($objectId -and $taskId) {
            if ($objectId -eq $taskId) { $exact += $task }
        }
        elseif ($task.Name -eq $Point.Name) { $byName += $task }
    }
    if (!$exact.Count) { $exact = $byName }
    if ($exact.Count -ne 1) { return $null }
    $status = [string](Get-PropertyValue $exact[0] @('Status','Result'))
    if ($status -in 'Warning','Success','Failed') { return ($status -eq 'Warning') }
    return $null
}

function Get-VeeamVmInventory {
    $stage = 'inventory'
    try {
        $servers = @(Get-VBRServer -ErrorAction Stop)
        $machines = @{}
        $names = @{}
        $objectIds = @{}
        $inventoryObjects = @{}
        $references = @{}
        $states = @{}
        foreach ($platform in 'VMware','HyperV') {
            if ($platform -eq 'VMware') {
                if (!($servers | Where-Object { $_.Type -in 'VC','ESXi','VCenter','ESX' })) { continue }
                $entities = @(Find-VBRViEntity -VMsAndTemplates -ErrorAction Stop)
            }
            else {
                if (!($servers | Where-Object { $_.Type -in 'HvServer','HvCluster','Scvmm','HyperV' })) { continue }
                $entities = @(Find-VBRHvEntity -HostsAndVMs -ErrorAction Stop)
            }
            if (!$entities.Count) { throw 'Empty infrastructure response' }
            foreach ($vm in $entities) {
                if ($vm.Type -notin 'Vm','VirtualMachine' -or (Convert-ToBoolean $vm.IsTemplate)) { continue }
                $id = Get-VmInventoryId $vm $platform
                $name = [string]$vm.Name
                if (!$name) { throw 'Missing VM name' }
                if ($machines.ContainsKey($id)) {
                    if ($machines[$id].name -ne $name -or $states[$id] -ne $vm.PowerState) { throw 'Inconsistent inventory' }
                    continue
                }
                $machines[$id] = [ordered]@{ id=$id; name=$name; platform=$platform; last=$null; warning=$null; known=$true }
                $states[$id] = [string]$vm.PowerState
                if (!$names.ContainsKey($name)) { $names[$name] = @() }
                $names[$name] += $id
                if ($vm.ObjectId -and [string]$vm.ObjectId -ne [string][guid]::Empty) {
                    if ($objectIds.ContainsKey([string]$vm.ObjectId)) { throw 'Duplicate VM object ID' }
                    $objectIds[[string]$vm.ObjectId] = $id
                    $inventoryObjects[$id] = [string]$vm.ObjectId
                }
                if ($vm.Reference -and $vm.ConnHostId) {
                    $references["$platform|$($vm.ConnHostId)|$($vm.Reference)"] = $id
                }
            }
        }
        if (!$machines.Count) { throw 'No identifiable VMs' }

        $stage = 'restore_points'
        $backups = @(Get-VBRBackup -ErrorAction Stop | Where-Object {
            $_.JobType -notmatch 'Replica|CDP|Snapshot|Endpoint|Agent|NASBackup|FileBackup|Tape' -and !(Convert-ToBoolean $_.IsReplica)
        })
        $latest = @{}
        $sources = @{}
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if ($backups.Count) {
            $points = @(Get-VBRRestorePoint -Backup $backups -ErrorAction Stop)
            if (!$points.Count) { throw 'Empty restore point response' }
            foreach ($point in $points) {
                if ($point.Type -match 'Replica|Snapshot|CDP' -or (Convert-ToBoolean $point.IsCorrupted) -or
                    (Convert-ToBoolean $point.IsIncomplete) -or !(Convert-ToBoolean $point.IsConsistent $true)) { continue }
                $name = [string](Get-PropertyValue $point @('Name','VmName'))
                $objectId = [string]$point.ObjectId
                $ref = Get-PropertyValue $point @('ObjectRef','VmRef','Reference')
                $hint = Get-JobPlatform $point ''
                $id = $objectIds[$objectId]
                if (!$id -and $ref -and $point.ConnHostId -and $hint -in 'VMware','HyperV') {
                    $id = $references["$hint|$($point.ConnHostId)|$ref"]
                    if (!$id) { continue }
                }
                if (!$id) {
                    if (!$name) { throw 'Unidentified restore point' }
                    if (!$names.ContainsKey($name)) { continue }
                    $candidates = $names[$name]
                    if ($hint -in 'VMware','HyperV') {
                        $candidates = @($candidates | Where-Object { $machines[$_].platform -eq $hint })
                    }
                    if ($candidates.Count -ne 1) {
                        foreach ($candidate in $candidates) { $machines[$candidate].known = $false }
                        continue
                    }
                    $id = $candidates[0]
                    if ($objectId -and $inventoryObjects[$id] -and $inventoryObjects[$id] -ne $objectId) {
                        $machines[$id].known = $false
                    }
                }
                if ($objectId -and $sources[$id] -and $sources[$id] -ne $objectId) { $machines[$id].known = $false }
                if ($objectId) { $sources[$id] = $objectId }
                if ($states[$id] -notin 'PoweredOn','Running','On') { continue }
                $time = Get-PropertyValue $point @('CreationTimeUtc','CreationTime')
                if (!$time) { $machines[$id].known = $false; continue }
                $at = [datetime]$time
                if ($point.CreationTimeUtc) { $at = [datetime]::SpecifyKind($at,[DateTimeKind]::Utc) }
                $unix = ([DateTimeOffset]$at).ToUnixTimeSeconds()
                if ($unix -le 0 -or $unix -gt $now + 300) { $machines[$id].known = $false; continue }
                if ($unix -gt $machines[$id].last) {
                    $machines[$id].last = $unix
                    $latest[$id] = $point
                }
            }
        }

        # A session warning may belong to another VM. Read each distinct
        # producing session only once and match the actual task.
        $stage = 'tasks'
        $runs = @{}
        $rows = foreach ($id in $machines.Keys) {
            if ($states[$id] -in 'PoweredOff','Off','Suspended','Saved','Paused') { continue }
            $vm = $machines[$id]
            if ($states[$id] -notin 'PoweredOn','On','Running') { $vm.known = $false; $vm.powerUnknown = $true }
            $run = [string]$latest[$id].JobRunId
            if ($vm.known -and $run -and $run -ne [string][guid]::Empty) {
                if (!$runs.ContainsKey($run)) { $runs[$run] = @() }
                $runs[$run] += $id
            }
            $vm
        }
        if ($runs.Count) {
            try {
                $sessions = @(Get-VBRBackupSession -Id @($runs.Keys) -ErrorAction Stop)
                foreach ($session in $sessions) {
                    $run = [string]$session.Id
                    if (!$runs.ContainsKey($run)) { continue }
                    try { $tasks = @(Get-VBRTaskSession -Session $session -ErrorAction Stop) }
                    catch { continue }
                    foreach ($id in $runs[$run]) {
                        if ($id) { $machines[$id].warning = Get-VmTaskWarning $latest[$id] $tasks }
                    }
                }
            }
            catch { Add-CollectorError 'tasks' (Get-CollectorFailure $_) }
        }
        $script:Result.inventory = [ordered]@{ sampled=$now; data=@($rows) }
    }
    catch {
        Add-CollectorError $stage (Get-CollectorFailure $_)
    }
}

function Get-VeeamServices {
    try {
        $services = @(Get-Service -Name "Veeam*" -ErrorAction Stop | Sort-Object Name)
        $backupStatus = 'Missing'
        foreach ($service in $services) {
            if ($service.Name -eq 'VeeamBackupSvc') { $backupStatus = [string]$service.Status }
            $script:Result.services.data += [ordered]@{
                name = $service.Name
                displayName = $service.DisplayName
                status = [string] $service.Status
                startType = [string] (Get-PropertyValue $service @("StartType") "")
            }
        }
        $script:Result.services.backupStatus = $backupStatus
    }
    catch {
        $script:Result.services.Remove('data')
        Add-CollectorError 'services' (Get-CollectorFailure $_)
    }
}

function Get-NormalizedJobType {
    param([object] $Job)

    $type = Get-PropertyValue $Job @("JobType", "Type", "TypeToString") ""
    if ([string]::IsNullOrWhiteSpace([string] $type)) {
        $type = Invoke-ObjectMethod $Job @("GetTypeToString") ""
    }
    if ([string]::IsNullOrWhiteSpace([string] $type)) {
        $type = $Job.GetType().Name
    }

    return [string] $type
}

function Get-JobPlatform {
    param([object] $Job, [string] $Type)

    foreach ($hint in @($Job.Platform, $Job.SourcePlatform, $Job.BackupPlatform,
            $Job.JobType, $Job.TypeToString, $Type)) {
        if ("$hint" -match 'Hyper[- ]?V|^Hv') { return 'HyperV' }
        if ("$hint" -match 'Cloud Director|vCloud|Vcd') { return 'VMware Cloud Director' }
        if ("$hint" -match 'VMware|VSphere|^Vi(Backup|Replica|$)') { return 'VMware' }
    }
    return "Other"
}

function Get-JobId {
    param([object]$Job)
    $value = Get-PropertyValue $Job @('Id','Uid','Guid','JobId')
    return [string](Get-PropertyValue $value @('Guid') $value)
}

function Get-VeeamJobs {
    if (-not (Get-CommandIfAvailable "Get-VBRJob")) {
        return
    }

    try {
        $jobs = [ordered]@{}
        foreach ($job in @(Get-VBRJob -ErrorAction Stop)) {
            $id = Get-JobId $job
            if (!$id) { $id = ([string]$job.Name -replace '[^\w.-]', '_') }
            if (!$id) { throw 'Missing job identifier' }
            $jobs[$id] = $job
        }
        # A copy job may also appear as a regular CBackupJob. Keep its ID and
        # methods. The copy wrapper supplies the authoritative enable flag.
        $copies = @{}
        if ($modern) {
            try {
                foreach ($copy in @(Get-VBRBackupCopyJob -ErrorAction Stop)) {
                    $id = Get-JobId $copy
                    if (!$id) { $id = Get-JobId $copy.Job }
                    if (!$id) { throw 'Missing Backup Copy identifier' }
                    $copies[$id] = $copy
                    if (!$jobs.Contains($id)) {
                        $jobs[$id] = if ($copy.Job -and (Get-JobId $copy.Job) -eq $id) { $copy.Job } else { $copy }
                    }
                }
            }
            catch {
                Add-CollectorError 'backup_copy' ("Get-VBRBackupCopyJob failed. " + (Get-CollectorFailure $_))
            }
        }

        foreach ($id in $jobs.Keys) {
            $job = $jobs[$id]
            $copy = $copies[$id]
            $name = [string] (Get-PropertyValue $job @("Name") (Get-PropertyValue $copy @("Name") $id))
            $type = if ($copy) { 'BackupCopy' } else { Get-NormalizedJobType -Job $job }
            $platform = Get-JobPlatform $job $type
            if ($copy -and $platform -eq 'Other') { $platform = Get-JobPlatform $copy $type }
            $enabled = Get-PropertyValue $job @("IsScheduleEnabled", "IsEnabled", "ScheduleEnabled") $true
            if ($copy) {
                $enabled = Get-PropertyValue $copy @('IsEnabled','Enabled','IsScheduleEnabled') (Get-PropertyValue $job @('IsEnabled') $enabled)
            }
            $isEnabled = Convert-ToBoolean $enabled $true
            $isRunning = Convert-ToBoolean (Get-PropertyValue $job @("IsRunning") $false) $false

            $lastSession = Invoke-ObjectMethod $job @("FindLastSession", "GetLastSession") $null
            $sessionFailed = $false
            $lastResult = Get-PropertyValue $job @("LastResult") (Get-PropertyValue $copy @('LastResult'))
            if ($null -eq $lastResult) {
                $lastResult = Invoke-ObjectMethod $job @("GetLastResult") $null
            }
            # Only request one session if neither the job nor the legacy methods
            # supplied a result. VBR excludes VM copy and file copy from -Job.
            if ($modern -and $null -eq $lastResult -and !$lastSession -and
                $type -notmatch '^(FileCopy|VmCopy|Copy)$' -and (Get-CommandIfAvailable 'Get-VBRSession')) {
                try { $lastSession = Get-VBRSession -Job $job -Last -ErrorAction Stop }
                catch {
                    $sessionFailed = $true
                    if ('job_session' -notin $script:Result.errors.area) {
                        Add-CollectorError 'job_session' ("Last session unavailable for one or more jobs. " + (Get-CollectorFailure $_))
                    }
                }
            }
            if ($null -eq $lastResult -and $lastSession) {
                $lastResult = Get-PropertyValue $lastSession @("Result", "ResultName") "Unknown"
            }
            if ($null -eq $lastResult) {
                $lastResult = "Unknown"
            }

            $lastState = Get-PropertyValue $job @("LastState") (Get-PropertyValue $copy @('LastState'))
            if ($null -eq $lastState) {
                $lastState = Invoke-ObjectMethod $job @("GetLastState") $null
            }
            if ($null -eq $lastState -and $lastSession) {
                $lastState = Get-PropertyValue $lastSession @("State", "StateName") "Unknown"
            }
            if ($null -eq $lastState) {
                $lastState = if ($isRunning) { "Running" } else { "Stopped" }
            }

            $lastStart = $null
            $lastEnd = $null
            if ($lastSession) {
                $lastStart = Get-PropertyValue $lastSession @("CreationTime", "CreationTimeUTC", "StartTime", "StartTimeUtc") $null
                $lastEnd = Get-PropertyValue $lastSession @("EndTime", "EndTimeUTC", "StopTime", "StopTimeUtc") $null
            }

            $row = [ordered]@{
                id = $id
                name = $name
                type = [string] $type
                platform = $platform
                isEnabled = $isEnabled
                isRunning = $isRunning
                lastResult = [string] $lastResult
                lastState = [string] $lastState
                lastStartTime = Convert-ToIsoUtc $lastStart
                lastEndTime = Convert-ToIsoUtc $lastEnd
                description = [string] (Get-PropertyValue $job @("Description") "")
            }
            if ($sessionFailed) {
                foreach ($key in 'lastResult','lastState','lastStartTime','lastEndTime') { $row.Remove($key) }
            }
            $script:Result.jobs.data += $row
        }
    }
    catch {
        Add-CollectorError 'jobs' (Get-CollectorFailure $_)
    }
}

function Get-RepositorySpaceValue {
    param(
        [object] $Repository,
        [string[]] $Names
    )

    $value = Get-PropertyValue $Repository $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull (Get-PropertyValue $value @('InBytes') $value)
    }

    $info = Get-PropertyValue $Repository @("Info") $null
    $value = Get-PropertyValue $info $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull (Get-PropertyValue $value @('InBytes') $value)
    }

    $container = Invoke-ObjectMethod $Repository @("GetContainer") $null
    $value = Get-PropertyValue $container $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull (Get-PropertyValue $value @('InBytes') $value)
    }

    return $null
}

function Get-VeeamRepositories {
    if (-not (Get-CommandIfAvailable "Get-VBRBackupRepository")) {
        Add-CollectorError -Area "repositories" -Message "Get-VBRBackupRepository is not available."
        return
    }

    try {
        $repositories = @(Get-VBRBackupRepository)

        foreach ($repository in $repositories) {
            $idObject = Get-PropertyValue $repository @("Id", "Uid", "Guid") ""
            $id = [string] $idObject
            if ($idObject -and $idObject.PSObject.Properties["Guid"]) {
                $id = [string] $idObject.Guid
            }

            $name = [string] (Get-PropertyValue $repository @("Name") $id)
            if ([string]::IsNullOrWhiteSpace($id)) {
                $id = ($name -replace '[^\w.-]', '_')
            }

            $hostObject = Get-PropertyValue $repository @("Host") $null
            $hostName = [string] (Get-PropertyValue $hostObject @("Name", "HostName") "")
            $total = Get-RepositorySpaceValue $repository @("CachedTotalSpace", "TotalSpace", "Capacity")
            $free = Get-RepositorySpaceValue $repository @("CachedFreeSpace", "FreeSpace", "Free")
            $used = $null
            $freePercent = $null

            if ($null -ne $total -and $null -ne $free -and $total -gt 0 -and $free -ge 0 -and $free -le $total) {
                $used = $total - $free
                $freePercent = [math]::Round(($free / $total) * 100, 2)
            }
            elseif ($null -ne $free -and ($free -lt 0 -or ($null -ne $total -and $free -gt $total))) {
                $free = $null
            }

            $script:Result.repositories.data += [ordered]@{
                id = $id
                name = $name
                type = [string] (Get-PropertyValue $repository @("Type", "RepositoryType") "")
                path = [string] (Get-PropertyValue $repository @("Path", "FriendlyPath") "")
                host = $hostName
                totalBytes = $total
                freeBytes = $free
                usedBytes = $used
                freePercent = $freePercent
                status = [string] (Get-PropertyValue $repository @("Status", "State") "Unknown")
            }
        }
    }
    catch {
        Add-CollectorError 'repositories' (Get-CollectorFailure $_)
    }
}

function Get-VeeamLicense {
    $licenseCommand = Get-CommandIfAvailable "Get-VBRInstalledLicense"
    if (-not $licenseCommand) {
        $script:Result.license.status = "Unsupported"
        $script:Result.license.daysRemaining = 99999
        Add-CollectorError -Area "license" -Message "Get-VBRInstalledLicense is not available on this Veeam PowerShell version."
        return
    }

    try {
        $license = Get-VBRInstalledLicense
        if ($null -eq $license) { throw 'No license object' }
        $expiration = Get-PropertyValue $license @("ExpirationDate", "ExpirationTime", "Expiration") $null
        $supportExpiration = Get-PropertyValue $license @("SupportExpirationDate", "SupportExpirationTime", "SupportExpiration") $null

        $daysRemaining = 99999
        if ($expiration) {
            try {
                $daysRemaining = [math]::Ceiling((([datetime] $expiration).ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalDays)
            }
            catch {
                $daysRemaining = 99999
                Add-CollectorError -Area "license" -Message ("Could not parse license expiration date: {0}" -f $expiration)
            }
        }

        $supportDaysRemaining = 99999
        if ($supportExpiration) {
            try {
                $supportDaysRemaining = [math]::Ceiling((([datetime] $supportExpiration).ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalDays)
            }
            catch {
                $supportDaysRemaining = 99999
                Add-CollectorError -Area "license" -Message ("Could not parse support expiration date: {0}" -f $supportExpiration)
            }
        }

        $script:Result.license = [ordered]@{
            status = [string] (Get-PropertyValue $license @("Status", "LicenseStatus") "Unknown")
            type = [string] (Get-PropertyValue $license @("Type", "LicenseType") "")
            edition = [string] (Get-PropertyValue $license @("Edition") "")
            expirationDate = Convert-ToIsoUtc $expiration
            supportExpirationDate = Convert-ToIsoUtc $supportExpiration
            daysRemaining = $daysRemaining
            supportDaysRemaining = $supportDaysRemaining
        }
    }
    catch {
        $script:Result.license.status = "Error"
        $script:Result.license.daysRemaining = 99999
        Add-CollectorError 'license' (Get-CollectorFailure $_)
    }
}

function Get-VeeamSessions {
    $sessionCommandName = $null
    if (Get-CommandIfAvailable "Get-VBRBackupSession") {
        $sessionCommandName = "Get-VBRBackupSession"
    }
    elseif (!$modern -and (Get-CommandIfAvailable "Get-VBRSession")) {
        $sessionCommandName = "Get-VBRSession"
    }

    if (-not $sessionCommandName) {
        Add-CollectorError -Area "sessions" -Message "No supported Veeam session cmdlet was found."
        return
    }

    try {
        $createdAfter = (Get-Date).AddDays(-1 * $RecentSessionDays)
        $sessions = @(& $sessionCommandName |
            Where-Object {
                $created = Get-PropertyValue $_ @("CreationTime", "CreationTimeUTC", "StartTime", "StartTimeUtc") $null
                if ($null -eq $created) {
                    return $true
                }
                ([datetime] $created) -ge $createdAfter
            } |
            Sort-Object @{ Expression = {
                Get-PropertyValue $_ @("CreationTime", "CreationTimeUTC", "StartTime", "StartTimeUtc") ([datetime]::MinValue)
            }; Descending = $true } |
            Select-Object -First $MaxSessions)

        foreach ($session in $sessions) {
            $idObject = Get-PropertyValue $session @("Id", "Uid", "Guid") ""
            $id = [string] $idObject
            if ($idObject -and $idObject.PSObject.Properties["Guid"]) {
                $id = [string] $idObject.Guid
            }

            $script:Result.sessions.data += [ordered]@{
                id = $id
                name = [string] (Get-PropertyValue $session @("Name", "JobName") $id)
                type = [string] (Get-PropertyValue $session @("JobType", "Type") "")
                result = [string] (Get-PropertyValue $session @("Result", "ResultName") "Unknown")
                state = [string] (Get-PropertyValue $session @("State", "StateName") "Unknown")
                creationTime = Convert-ToIsoUtc (Get-PropertyValue $session @("CreationTime", "CreationTimeUTC", "StartTime", "StartTimeUtc") $null)
                endTime = Convert-ToIsoUtc (Get-PropertyValue $session @("EndTime", "EndTimeUTC", "StopTime", "StopTimeUtc") $null)
            }
        }
    }
    catch {
        Add-CollectorError 'sessions' (Get-CollectorFailure $_)
    }
}

function Update-Summary {
    $jobs = @($script:Result.jobs.data)
    $repositories = @($script:Result.repositories.data)
    $services = @($script:Result.services.data)
    $sessions = @($script:Result.sessions.data)

    $script:Result.summary = [ordered]@{
        errors_count = @($script:Result.errors).Count
        jobs_total = $jobs.Count
        jobs_enabled = @($jobs | Where-Object { $_.isEnabled -eq $true }).Count
        jobs_disabled = @($jobs | Where-Object { $_.isEnabled -eq $false }).Count
        jobs_failed = @($jobs | Where-Object { $_.lastResult -match "Failed|Error" }).Count
        jobs_warning = @($jobs | Where-Object { $_.lastResult -match "Warning" }).Count
        repositories_total = $repositories.Count
        sessions_recent_total = $sessions.Count
        veeam_services_total = $services.Count
        veeam_services_running = @($services | Where-Object { $_.status -eq "Running" }).Count
    }

    # An absent JSON path is discarded by Zabbix. A real, successful empty
    # inventory still returns [] and a zero total.
    $failed = @($script:Result.errors | ForEach-Object { $_.area })
    if ('services' -in $failed) {
        $script:Result.summary.Remove('veeam_services_total')
        $script:Result.summary.Remove('veeam_services_running')
    }
    if ('backup_copy' -in $failed) {
        # Keep valid individual results, but never discover a partial inventory.
        $script:Result.jobs.partial = $true
        foreach ($key in @($script:Result.summary.Keys)) {
            if ($key -like 'jobs_*') { $script:Result.summary.Remove($key) }
        }
    }
    if ('job_session' -in $failed) {
        $script:Result.summary.Remove('jobs_failed')
        $script:Result.summary.Remove('jobs_warning')
    }
    $unavailable = !$script:Result.veeam.powershell.get_vbr_job_available -or
        ($modern -and !$script:Result.veeam.powershell.connected)
    foreach ($area in 'jobs','repositories','sessions') {
        if ($unavailable -or $area -in $failed) {
            $script:Result[$area].Remove('data')
            foreach ($key in @($script:Result.summary.Keys)) {
                if ($key -like "$($area)_*") { $script:Result.summary.Remove($key) }
            }
        }
    }
    if ($unavailable -or $script:Result.license.status -eq 'Error') {
        $script:Result.license = [ordered]@{ status = 'Unavailable' }
    }
    $script:Result.error = (@($script:Result.errors) | ForEach-Object { "[{0}] {1}" -f $_.area, $_.message }) -join "; "
}

if ($CheckCertificate) {
    if (!$TrustSha256 -or !(Test-VbrLoopbackCertificate $TrustSha256)) { throw 'TLS: local VBR certificate check failed.' }
    Write-Output 'TLS_OK'
    return
}

$script:Result = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    hostname = $env:COMPUTERNAME
    script_version = "0.4.2"
    powershell = [ordered]@{
        version = $PSVersionTable.PSVersion.ToString()
        edition = [string] $PSVersionTable.PSEdition
        is_64bit = [Environment]::Is64BitProcess
    }
    veeam = New-OrderedMap
    services = [ordered]@{ data = @() }
    license = [ordered]@{
        status = "Unknown"
        type = ""
        edition = ""
        expirationDate = $null
        supportExpirationDate = $null
        daysRemaining = 99999
        supportDaysRemaining = 99999
    }
    jobs = [ordered]@{ data = @() }
    repositories = [ordered]@{ data = @() }
    sessions = [ordered]@{ data = @() }
    summary = New-OrderedMap
    errors = @()
    error = ""
}

$script:Result.veeam.version = Get-VeeamBackupVersion
$modern = $Inventory -or $Vbr13 -or $PSVersionTable.PSVersion.Major -ge 7 -or $script:Result.veeam.version.version -match '^13\.'
Get-VeeamServices
$script:Result.veeam.powershell = [ordered]@{
    loaded = $false
    loaded_from = @()
    get_vbr_job_available = $false
    connected = $false
}
try {
    if ($modern -and $script:Result.services.backupStatus -in 'Stopped','Missing','Paused') {
        # A connection timeout must not mask a stopped local backup service.
        $script:Result.veeam.powershell.Remove('get_vbr_job_available')
    }
    elseif ($modern) {
        Invoke-Vbr13Collection 6>$null | Out-Null
    }
    else {
        $script:Result.veeam.powershell = Import-LegacyVeeamPowerShell 6>$null
        if ($script:Result.veeam.powershell.get_vbr_job_available) {
            Invoke-VeeamQueries 6>$null | Out-Null
        }
    }
}
catch {
    Add-CollectorError 'collector' (Get-CollectorFailure $_)
    $script:Result.veeam.powershell.get_vbr_job_available = $false
}
Update-Summary

if ($Inventory) {
    if (!$script:Result.inventory -and !$script:Result.error) { $script:Result.error = 'Veeam Backup Service unavailable' }
    [ordered]@{ script_version=$script:Result.script_version; inventory=$script:Result.inventory; error=$script:Result.error } |
        ConvertTo-Json -Depth 8 -Compress
}
else {
    $script:Result | ConvertTo-Json -Depth 10 -Compress
}
