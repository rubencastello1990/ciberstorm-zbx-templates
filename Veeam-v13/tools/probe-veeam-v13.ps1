param(
    [Parameter(Mandatory = $true)]
    [string] $ApiUrl,

    [Parameter(Mandatory = $true)]
    [string] $User,

    [string] $Password,

    [ValidateSet("auto", "1.3-rev2", "1.3-rev1", "1.3-rev0")]
    [string] $ApiVersion = "auto",

    [int] $CreatedAfterDays = 7,

    [int] $FullMaxAgeDays = 15,

    [switch] $SkipCertificateCheck,

    [string] $OutFile = ""
)

$ErrorActionPreference = "Stop"

if (-not $ApiUrl.StartsWith("https://", [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "ApiUrl must use HTTPS."
}

if ([string]::IsNullOrWhiteSpace($Password)) {
    $securePassword = Read-Host "Veeam password" -AsSecureString
    $passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    try {
        $Password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
}

if ($ApiUrl.EndsWith("/")) {
    $ApiUrl = $ApiUrl.TrimEnd("/")
}

if ($SkipCertificateCheck -and $PSVersionTable.PSVersion.Major -lt 6) {
    [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
}

function Invoke-VeeamRequest {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Method,

        [Parameter(Mandatory = $true)]
        [string] $Uri,

        [hashtable] $Headers = @{},

        [object] $Body = $null,

        [string] $ContentType = "application/json"
    )

    $params = @{
        Method = $Method
        Uri = $Uri
        Headers = $Headers
        TimeoutSec = 60
    }

    if ($null -ne $Body) {
        $params.Body = $Body
        $params.ContentType = $ContentType
    }

    if ($SkipCertificateCheck -and $PSVersionTable.PSVersion.Major -ge 6) {
        $params.SkipCertificateCheck = $true
    }

    Invoke-RestMethod @params
}

function Invoke-VeeamPagedGet {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [hashtable] $Headers
    )

    $limit = 500
    $skip = 0
    $items = @()
    $last = $null

    do {
        $separator = if ($Path.Contains("?")) { "&" } else { "?" }
        $uri = "{0}/{1}{2}skip={3}&limit={4}" -f $ApiUrl, $Path, $separator, $skip, $limit
        $last = Invoke-VeeamRequest -Method GET -Uri $uri -Headers $Headers

        if ($null -eq $last.data) {
            return $last
        }

        $items += @($last.data)
        $count = @($last.data).Count
        $skip += $count
        $total = if ($last.pagination -and $null -ne $last.pagination.total) { [int] $last.pagination.total } else { $skip }
    } while ($count -eq $limit -and $skip -lt $total)

    [pscustomobject]@{
        data = $items
        pagination = [pscustomobject]@{
            total = $items.Count
            count = $items.Count
        }
    }
}

function Resolve-VeeamApiVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string] $RequestedVersion
    )

    if ($RequestedVersion -ne "auto") {
        return $RequestedVersion
    }

    $candidates = @("1.3-rev2", "1.3-rev1", "1.3-rev0")
    $attempts = @()

    foreach ($candidate in $candidates) {
        try {
            $headers = @{ "x-api-version" = $candidate }
            $null = Invoke-VeeamRequest -Method GET -Uri "$ApiUrl/api/v1/serverTime" -Headers $headers
            return $candidate
        }
        catch {
            $attempts += "${candidate}=unsupported"
        }
    }

    throw "Unable to negotiate a supported REST API revision ($($attempts -join ', '))."
}

function Get-RestorePointFullAudit {
    param(
        [object[]] $RestorePoints = @(),
        [object[]] $Backups = @(),
        [int] $MaxAgeDays = 15
    )

    $backupMap = @{}
    foreach ($backup in @($Backups)) {
        if ($backup.id) {
            $backupMap[[string] $backup.id] = $backup
        }
    }

    $groups = @{}
    foreach ($point in @($RestorePoints)) {
        if (-not $point.creationTime) {
            continue
        }

        try {
            $timestamp = ([datetimeoffset]::Parse([string] $point.creationTime)).UtcDateTime
        }
        catch {
            continue
        }

        $backupId = if ($point.backupId) { [string] $point.backupId } else { "unknown" }
        $name = if ($point.name) { [string] $point.name } else { "Unknown" }
        $platform = if ($point.platformName) { [string] $point.platformName } else { "Unknown" }
        $type = if ($point.type) { [string] $point.type } else { "Unknown" }
        $backupName = $backupId

        if ($backupMap.ContainsKey($backupId)) {
            $backup = $backupMap[$backupId]
            if ($backup.name) {
                $backupName = [string] $backup.name
            }
            elseif ($backup.jobName) {
                $backupName = [string] $backup.jobName
            }
        }

        $key = "{0}|{1}|{2}" -f $backupId, $platform, $name
        if (-not $groups.ContainsKey($key)) {
            $groups[$key] = [ordered]@{
                name = $name
                platformName = $platform
                backupId = $backupId
                backupName = $backupName
                latestRestorePointUtc = $null
                latestRestorePointType = "Unknown"
                latestFullUtc = $null
                restorePointsCount = 0
                fullRestorePointsCount = 0
                points = @()
            }
        }

        $group = $groups[$key]
        $isFull = $type.ToLowerInvariant().Contains("full")
        $group.restorePointsCount++
        $group.points += [pscustomobject]@{
            timestamp = $timestamp
            isFull = $isFull
        }

        if ($null -eq $group.latestRestorePointUtc -or $timestamp -gt $group.latestRestorePointUtc) {
            $group.latestRestorePointUtc = $timestamp
            $group.latestRestorePointType = $type
        }

        if ($isFull) {
            $group.fullRestorePointsCount++
            if ($null -eq $group.latestFullUtc -or $timestamp -gt $group.latestFullUtc) {
                $group.latestFullUtc = $timestamp
            }
        }
    }

    $now = (Get-Date).ToUniversalTime()
    $chains = foreach ($group in $groups.Values) {
        $latestFullAgeDays = 99999
        $latestRestorePointAgeDays = 99999
        $incrementCountAfterFull = 0

        if ($null -ne $group.latestFullUtc) {
            $latestFullAgeDays = [math]::Round(($now - $group.latestFullUtc).TotalDays, 1)
        }
        if ($null -ne $group.latestRestorePointUtc) {
            $latestRestorePointAgeDays = [math]::Round(($now - $group.latestRestorePointUtc).TotalDays, 1)
        }

        foreach ($point in @($group.points)) {
            if (-not $point.isFull -and ($null -eq $group.latestFullUtc -or $point.timestamp -gt $group.latestFullUtc)) {
                $incrementCountAfterFull++
            }
        }

        [pscustomobject]@{
            name = $group.name
            platformName = $group.platformName
            backupId = $group.backupId
            backupName = $group.backupName
            latestFullCreationTime = if ($group.latestFullUtc) { $group.latestFullUtc.ToString("yyyy-MM-ddTHH:mm:ssZ") } else { "Never" }
            latestFullAgeDays = $latestFullAgeDays
            latestRestorePointAgeDays = $latestRestorePointAgeDays
            latestRestorePointType = $group.latestRestorePointType
            incrementCountAfterFull = $incrementCountAfterFull
            restorePointsCount = $group.restorePointsCount
            fullRestorePointsCount = $group.fullRestorePointsCount
        }
    }

    $stale = @($chains | Where-Object { $_.latestFullAgeDays -gt $MaxAgeDays } | Sort-Object latestFullAgeDays -Descending)

    [pscustomobject]@{
        maxAgeDays = $MaxAgeDays
        totalChains = @($chains).Count
        staleFullCount = $stale.Count
        noFullCount = @($chains | Where-Object { $_.fullRestorePointsCount -eq 0 }).Count
        staleFull = @($stale | Select-Object -First 20)
    }
}

$requestedApiVersion = $ApiVersion
$effectiveApiVersion = Resolve-VeeamApiVersion -RequestedVersion $requestedApiVersion

$loginHeaders = @{
    "x-api-version" = $effectiveApiVersion
}

$loginBody = "grant_type=password&username={0}&password={1}" -f [uri]::EscapeDataString($User), [uri]::EscapeDataString($Password)
$token = Invoke-VeeamRequest -Method POST -Uri "$ApiUrl/api/oauth2/token" -Headers $loginHeaders -Body $loginBody -ContentType "application/x-www-form-urlencoded"

$headers = @{
    "Authorization" = "Bearer $($token.access_token)"
    "x-api-version" = $effectiveApiVersion
}

$createdAfter = (Get-Date).AddDays(-1 * $CreatedAfterDays).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$endpoints = [ordered]@{
    server_info = "api/v1/serverInfo"
    license = "api/v1/license"
    backups = "api/v1/backups"
    restore_points = "api/v1/restorePoints"
    jobs = "api/v1/jobs"
    jobs_states = "api/v1/jobs/states"
    sessions = "api/v1/sessions?createdAfterFilter=$([uri]::EscapeDataString($createdAfter))"
    repositories_states = "api/v1/backupInfrastructure/repositories/states"
    proxies = "api/v1/backupInfrastructure/proxies"
    managed_servers = "api/v1/backupInfrastructure/managedServers"
}

$result = [ordered]@{
    api_url = $ApiUrl
    api_version_requested = $requestedApiVersion
    api_version_effective = $effectiveApiVersion
    api_version_fallback = ($requestedApiVersion -eq "auto" -and $effectiveApiVersion -ne "1.3-rev2")
    created_after = $createdAfter
    full_max_age_days = $FullMaxAgeDays
    endpoints = [ordered]@{}
    job_type_counts = [ordered]@{}
    job_status_counts = [ordered]@{}
    restore_point_type_counts = [ordered]@{}
    full_restore_point_audit = [ordered]@{}
    server = [ordered]@{}
    license = [ordered]@{}
    errors = @()
}

$responses = @{}

foreach ($entry in $endpoints.GetEnumerator()) {
    try {
        if ($entry.Key -eq "server_info" -or $entry.Key -eq "license") {
            $response = Invoke-VeeamRequest -Method GET -Uri "$ApiUrl/$($entry.Value)" -Headers $headers
        }
        else {
            $response = Invoke-VeeamPagedGet -Path $entry.Value -Headers $headers
        }

        $count = if ($null -ne $response.data) { @($response.data).Count } else { 1 }
        $responses[$entry.Key] = $response
        $result.endpoints[$entry.Key] = [ordered]@{
            ok = $true
            path = $entry.Value
            count = $count
        }

        if ($entry.Key -eq "jobs_states" -and $null -ne $response.data) {
            foreach ($job in @($response.data)) {
                $type = if ($job.type) { [string] $job.type } else { "Unknown" }
                $status = if ($job.status) { [string] $job.status } else { "Unknown" }

                if (-not $result.job_type_counts.Contains($type)) {
                    $result.job_type_counts[$type] = 0
                }
                if (-not $result.job_status_counts.Contains($status)) {
                    $result.job_status_counts[$status] = 0
                }

                $result.job_type_counts[$type]++
                $result.job_status_counts[$status]++
            }
        }

        if ($entry.Key -eq "restore_points" -and $null -ne $response.data) {
            foreach ($restorePoint in @($response.data)) {
                $type = if ($restorePoint.type) { [string] $restorePoint.type } else { "Unknown" }

                if (-not $result.restore_point_type_counts.Contains($type)) {
                    $result.restore_point_type_counts[$type] = 0
                }

                $result.restore_point_type_counts[$type]++
            }
        }

        if ($entry.Key -eq "license") {
            $result.license.status = $response.status
            $result.license.type = $response.type
            $result.license.edition = $response.edition
            $result.license.expirationDate = $response.expirationDate

            if ($response.expirationDate) {
                $expiration = [datetime]::Parse($response.expirationDate).ToUniversalTime()
                $result.license.daysRemaining = [math]::Ceiling(($expiration - (Get-Date).ToUniversalTime()).TotalDays)
            }
        }

        if ($entry.Key -eq "server_info") {
            $result.server.name = $response.name
            $result.server.platform = $response.platform
            $result.server.buildVersion = $response.buildVersion
        }
    }
    catch {
        $result.endpoints[$entry.Key] = [ordered]@{
            ok = $false
            path = $entry.Value
            error = $_.Exception.Message
        }
        $result.errors += [ordered]@{
            endpoint = $entry.Key
            path = $entry.Value
            error = $_.Exception.Message
        }
    }
}

if ($responses.ContainsKey("restore_points")) {
    $backupData = if ($responses.ContainsKey("backups") -and $null -ne $responses["backups"].data) { @($responses["backups"].data) } else { @() }
    $result.full_restore_point_audit = Get-RestorePointFullAudit -RestorePoints @($responses["restore_points"].data) -Backups $backupData -MaxAgeDays $FullMaxAgeDays
}

$json = $result | ConvertTo-Json -Depth 8

if ($OutFile) {
    $json | Set-Content -LiteralPath $OutFile -Encoding UTF8
}

$json
