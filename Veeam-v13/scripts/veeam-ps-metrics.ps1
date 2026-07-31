param(
    [int] $RecentSessionDays = 7,
    [int] $MaxSessions = 100,
    [switch] $CollectSessions
)

$ErrorActionPreference = "Stop"
$WarningPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"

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

function Import-VeeamPowerShell {
    $loaded = $false
    $loadedFrom = @()

    if (Get-Command -Name Get-PSSnapin -ErrorAction SilentlyContinue) {
        try {
            $snapins = Get-PSSnapin -Registered -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like "*Veeam*" }

            foreach ($snapin in @($snapins)) {
                try {
                    Add-PSSnapin -Name $snapin.Name -ErrorAction SilentlyContinue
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
                Import-Module -Name $module.Name -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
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

function Get-VeeamServices {
    try {
        $services = Get-Service -Name "Veeam*" -ErrorAction SilentlyContinue | Sort-Object Name
        foreach ($service in @($services)) {
            $script:Result.services.data += [ordered]@{
                name = $service.Name
                displayName = $service.DisplayName
                status = [string] $service.Status
                startType = [string] (Get-PropertyValue $service @("StartType") "")
            }
        }
    }
    catch {
        Add-CollectorError -Area "services" -Message $_.Exception.Message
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
    param([string] $Type)

    if ($Type -match "HyperV|Hv") {
        return "HyperV"
    }
    if ($Type -match "Vmware|VMware|VSphere|vSphere") {
        return "VMware"
    }
    if ($Type -match "Cloud|Vcd") {
        return "VMware Cloud Director"
    }

    return "Other"
}

function Get-VeeamJobs {
    if (-not (Get-CommandIfAvailable "Get-VBRJob")) {
        return
    }

    try {
        $jobs = @(Get-VBRJob)

        foreach ($job in $jobs) {
            $idObject = Get-PropertyValue $job @("Id", "Uid", "Guid") ""
            $id = [string] $idObject
            if ($idObject -and $idObject.PSObject.Properties["Guid"]) {
                $id = [string] $idObject.Guid
            }
            if ([string]::IsNullOrWhiteSpace($id)) {
                $id = ([string] (Get-PropertyValue $job @("Name") "") -replace '[^\w.-]', '_')
            }

            $name = [string] (Get-PropertyValue $job @("Name") $id)
            $type = Get-NormalizedJobType -Job $job
            $platform = Get-JobPlatform -Type $type
            $isEnabled = Convert-ToBoolean (Get-PropertyValue $job @("IsScheduleEnabled", "IsEnabled", "ScheduleEnabled") $true) $true
            $isRunning = Convert-ToBoolean (Get-PropertyValue $job @("IsRunning") $false) $false

            $lastSession = Invoke-ObjectMethod $job @("FindLastSession", "GetLastSession") $null
            $lastResult = Invoke-ObjectMethod $job @("GetLastResult") $null
            if ($null -eq $lastResult -and $lastSession) {
                $lastResult = Get-PropertyValue $lastSession @("Result", "ResultName") "Unknown"
            }
            if ($null -eq $lastResult) {
                $lastResult = "Unknown"
            }

            $lastState = Invoke-ObjectMethod $job @("GetLastState") $null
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

            $script:Result.jobs.data += [ordered]@{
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
        }
    }
    catch {
        Add-CollectorError -Area "jobs" -Message $_.Exception.Message
    }
}

function Get-RepositorySpaceValue {
    param(
        [object] $Repository,
        [string[]] $Names
    )

    $value = Get-PropertyValue $Repository $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull $value
    }

    $info = Get-PropertyValue $Repository @("Info") $null
    $value = Get-PropertyValue $info $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull $value
    }

    $container = Invoke-ObjectMethod $Repository @("GetContainer") $null
    $value = Get-PropertyValue $container $Names $null
    if ($null -ne $value) {
        return Convert-ToInt64OrNull $value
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

            if ($null -ne $total -and $null -ne $free -and $total -gt 0) {
                $used = $total - $free
                $freePercent = [math]::Round(($free / $total) * 100, 2)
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
        Add-CollectorError -Area "repositories" -Message $_.Exception.Message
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
        Add-CollectorError -Area "license" -Message $_.Exception.Message
    }
}

function Get-VeeamSessions {
    $sessionCommandName = $null
    if (Get-CommandIfAvailable "Get-VBRBackupSession") {
        $sessionCommandName = "Get-VBRBackupSession"
    }
    elseif (Get-CommandIfAvailable "Get-VBRSession") {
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
        Add-CollectorError -Area "sessions" -Message $_.Exception.Message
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

    $script:Result.error = (@($script:Result.errors) | ForEach-Object { "[{0}] {1}" -f $_.area, $_.message }) -join "; "
}

$script:Result = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    hostname = $env:COMPUTERNAME
    script_version = "0.1.0"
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
$script:Result.veeam.powershell = Import-VeeamPowerShell

Get-VeeamServices
Get-VeeamLicense
Get-VeeamJobs
Get-VeeamRepositories
if ($CollectSessions) {
    Get-VeeamSessions
}
Update-Summary

$script:Result | ConvertTo-Json -Depth 10 -Compress
