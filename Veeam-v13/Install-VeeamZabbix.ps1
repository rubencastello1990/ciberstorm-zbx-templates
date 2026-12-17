#requires -Version 5.1
<#
.SYNOPSIS
  Instala el colector de CiberStorm en un servicio local de Zabbix para Windows.
.EXAMPLE
  .\Install-VeeamZabbix.ps1 -CheckOnly
.EXAMPLE
  .\Install-VeeamZabbix.ps1 -ServiceName 'Zabbix Agent 2'
#>
[CmdletBinding()]
param(
    [switch]$CheckOnly,
    [string]$ServiceName,
    [string]$IncludeDirectory,
    [string]$PowerShellPath,
    [string]$PowerShellMsi,
    [ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$TrustSha256
)

$ErrorActionPreference = 'Stop'
$Release = '0.4.2'
$CollectorHash = '040349A6072CE4B4D79EB5C849FF61866B5DD1BE70E0985D6858BD351400D942'
$Utf8 = [Text.UTF8Encoding]::new($false,$true)
$Collector = Join-Path $PSScriptRoot 'scripts\veeam-ps-metrics.ps1'

function Resolve-LocalFilePath([string]$Value, [string]$Base) {
    $s = $Value.Trim().Trim('"').Replace('/','\')
    if (!$s -or $s -match '[%"!\r\n*?]|^\s*\\|^.:.*:|^\w:(?!\\)' -or $s.Contains('$'+'{')) {
        throw "Ruta no admitida. Usa una ruta local sin variables ni comodines: $s"
    }
    if ($s -notmatch '^[A-Za-z]:\\') {
        if (!$Base) { throw "Se necesita ruta absoluta: $s" }
        $s = [IO.Path]::Combine($Base,$s)
    }
    [IO.Path]::GetFullPath($s)
}

function Get-AgentInstances($Services) {
    foreach ($svc in $Services) {
        $line = [Environment]::ExpandEnvironmentVariables([string]$svc.PathName)
        if ($line -notmatch '^\s*"?([^"]*?\\zabbix_agent(?:2|d)\.exe)"?(?=\s|$)(.*)$') { continue }
        $exe = $Matches[1]
        $tail = $Matches[2]
        [pscustomobject]@{Name=$svc.Name; Account=$svc.StartName; State=$svc.State; Exe=$exe; Arguments=$tail}
    }
}

function Select-AgentInstance($Agents,[string]$Name) {
    if ($Name) { $Agents = @($Agents | Where-Object Name -eq $Name) }
    if (!$Agents) { throw 'No se encuentra el servicio Agent/Agent 2. Comprueba -ServiceName.' }
    if (@($Agents).Count -gt 1) {
        foreach ($a in $Agents) { Write-Host "  $($a.Name)  $($a.Exe)" }
        throw 'Hay varios agentes. Repite con -ServiceName y el nombre exacto de uno.'
    }
    $a = @($Agents)[0]
    $exe = Resolve-LocalFilePath $a.Exe
    if (![IO.File]::Exists($exe)) { throw "Falta el ejecutable $exe" }
    $switches = [regex]::Matches($a.Arguments,'(?i)(?:^|\s)(?:-c(?:\s*=?\s*)|--config(?:\s+|=))(?:"([^"]+)"|([^\s"]+))(?=$|\s)')
    if (!$switches.Count) {
        if ($a.Arguments -match '(?:^|\s)(?:-c|--config)') { throw 'Argumento de configuracion ambiguo.' }
        $conf = [IO.Path]::ChangeExtension($exe,'conf')
    } elseif ($switches.Count -eq 1) {
        $conf = Resolve-LocalFilePath ($switches[0].Groups[1].Value + $switches[0].Groups[2].Value)
    } else { throw 'Hay varias configuraciones en el servicio.' }
    if (![IO.File]::Exists($conf)) { throw "No se encuentra la configuracion activa: $conf" }
    $a | Add-Member -NotePropertyName Config -NotePropertyValue $conf -Force
    $a
}

# Zabbix resolves relative Includes against the main configuration directory.
function Read-AgentConfig($Graph,[string]$Path,[int]$Depth=0) {
    if ($Depth -gt 10 -or $Graph.Files.Contains($Path)) { throw "Include circular o repetido: $Path" }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $raw = $Utf8.GetString($bytes)
    if ($raw.Contains([char]0)) { throw "Se requiere UTF-8: $Path" }
    $doc = @{Original=$raw; Text=$raw; Path=$Path; Eol=if ($raw.Contains("`r`n")) {"`r`n"} else {"`n"}}
    $Graph.Files[$Path] = $doc
    foreach ($line in ($raw.TrimStart([char]0xfeff) -split '\r?\n')) {
        if ($line -match '^\s*Include\s*=\s*(.+?)\s*$') {
            $spec = $Matches[1].Trim('"').Replace('/','\')
            $pattern = '*'
            if ($spec.Contains('*')) {
                $cut = $spec.LastIndexOf('\')
                $pattern = $spec.Substring($cut+1)
                $dir = if ($cut -lt 0) { $Graph.Base } else { Resolve-LocalFilePath $spec.Substring(0,$cut+1) $Graph.Base }
            } else {
                $dir = Resolve-LocalFilePath $spec $Graph.Base
                if ([IO.File]::Exists($dir)) {
                    Read-AgentConfig $Graph $dir ($Depth+1)
                    continue
                }
            }
            if ($pattern -match '[?%]' -or ![IO.Directory]::Exists($dir)) { throw "Revisa Include en $Path ($spec)" }
            $filter = '^'+[regex]::Escape($pattern).Replace('\*','.*')+'$'
            if ('veeam-powershell.conf' -match $filter) {
                $Graph.Dirs += [IO.DirectoryInfo]::new($dir).FullName.TrimEnd('\')
            }
            foreach ($child in [IO.Directory]::GetFiles($dir)) {
                if ([IO.Path]::GetFileName($child) -match $filter) { Read-AgentConfig $Graph $child ($Depth+1) }
            }
        } elseif ($line -match '^\s*UserParameter\s*=\s*veeam\.ps\.(metrics|inventory)\s*,(.*)$') {
            $key = $Matches[1]; $command = $Matches[2]
            if ($Graph.KeysFound.ContainsKey($key)) { throw "Clave duplicada veeam.ps.$key. Revisa $Path" }
            $Graph.KeysFound[$key] = $doc
            if ($command -match '\s-TrustSha256\b') {
                if ($command -notmatch '\s-TrustSha256\s+([0-9a-f]{64})(?=[\s)]|$)') { throw "Huella incorrecta en $Path" }
                $Graph.Pins += $Matches[1].ToUpperInvariant()
            }
            if ($command -match '(?i)\s-File\s+(?:"([^"]+)"|([^\s)]+))') {
                $old = $Matches[1]+$Matches[2]
                if ([IO.Path]::GetFileName($old) -ieq 'veeam-ps-metrics.ps1' -and [IO.Path]::IsPathRooted($old)) {
                    $Graph.Scripts += Resolve-LocalFilePath $old
                }
            }
        } elseif ($line -match '^\s*(Timeout|Server|ListenPort|ListenIP|TLSAccept|StartAgents)\s*=\s*(.*?)\s*$') {
            $key = $Matches[1]; $value = $Matches[2]
            if ($Graph.Settings.ContainsKey($key)) { throw "$key repetido en $Path" }
            $Graph.Settings[$key]=$value
            if ($key -eq 'Timeout') { $Graph.TimeoutDoc = $doc }
        }
    }
}

function Add-ConfigLine($Doc,[string]$Line) {
    if ($Doc.Text -and !$Doc.Text.EndsWith("`n")) { $Doc.Text += $Doc.Eol }
    $Doc.Text += $Line + $Doc.Eol
}

function New-AgentPlan($Agent,[string]$Runtime,[string]$IncludeDir,[string]$Pin) {
    $root = [IO.Path]::GetDirectoryName($Agent.Config)
    $g = @{Files=[ordered]@{}; Base=$root; Dirs=@(); Pins=@(); Runtime=$Runtime; Scripts=@(); KeysFound=@{}; Settings=@{}}
    Read-AgentConfig $g $Agent.Config
    $existing = @($g.Pins | Sort-Object -Unique)
    if ($existing.Count -gt 1) { throw 'Las claves tienen huellas TLS diferentes. Revisa el agente.' }
    if (!$Pin -and $existing.Count) { $Pin = $existing[0] }
    if ($Pin -and $Pin -notmatch '\A[0-9a-f]{64}\z') { throw 'Huella TLS incorrecta.' }
    $g.Pin = ([string]$Pin).ToUpperInvariant()
    $main = $g.Files[$Agent.Config]
    $previous = @($g.Scripts | Sort-Object -Unique)
    if ($previous.Count -gt 1) { throw 'Las claves apuntan a scripts distintos. Unifica las rutas antes de actualizar.' }
    $dest = if ($previous.Count) { $previous[0] } else { Join-Path ([IO.Path]::GetDirectoryName($Agent.Exe)) 'scripts\veeam-ps-metrics.ps1' }
    if ($g.Files.Contains($dest) -or $dest -eq $Collector) { throw 'Extrae el paquete fuera de las carpetas activas del agente.' }
    $target = $g.KeysFound.metrics
    if (!$target) { $target = $g.KeysFound.inventory }
    if ($target -and $IncludeDir -and [IO.Path]::GetDirectoryName($target.Path) -ne (Resolve-LocalFilePath $IncludeDir).TrimEnd('\')) {
        throw 'Hay claves en otra ubicacion. Omite -IncludeDirectory para actualizarlas donde estan.'
    }
    if (!$target) {
        $dirs = @($g.Dirs | Sort-Object -Unique)
        if ($IncludeDir) {
            $selected = (Resolve-LocalFilePath $IncludeDir).TrimEnd('\')
            if ($selected -notin $dirs) { throw 'La carpeta elegida no esta incluida para veeam-powershell.conf.' }
            $dirs = @($selected)
        }
        if ($dirs.Count -gt 1) { throw "Elige -IncludeDirectory entre: $($dirs -join ', ')" }
        if ($dirs.Count) {
            if (@($g.Dirs | Where-Object { $_ -eq $dirs[0] }).Count -gt 1) { throw 'Dos directivas Include cargarian el mismo fichero.' }
            $path = Join-Path $dirs[0] 'veeam-powershell.conf'
            if ($g.Files.Contains($path) -or [IO.File]::Exists($path)) { throw "Fichero existente sin claves reconocidas: $path" }
            $target = @{Original=$null;Text='';Path=$path;Eol=$main.Eol}
            $g.Files[$path] = $target
        } else { $target = $main }
    }
    foreach ($key in 'metrics','inventory') {
        $extra = if ($key -eq 'inventory') { ' -Inventory' } else { '' }
        if ($g.Pin) { $extra += ' -TrustSha256 '+$g.Pin }
        $line = 'UserParameter=veeam.ps.{0},("{1}" -NoLogo -NoProfile -NonInteractive -File "{2}" -Vbr13{3})' -f $key,$Runtime,$dest,$extra
        $doc = $g.KeysFound[$key]
        if ($doc) {
            $expr = '(?im)^([\uFEFF]?)[ \t]*UserParameter[ \t]*=[ \t]*veeam\.ps\.'+$key+'[ \t]*,[^\r\n]*'
            $doc.Text = [regex]::Replace($doc.Text,$expr,{param($m) $m.Groups[1].Value+$line})
        } else { $doc = $target; Add-ConfigLine $doc $line }
        Write-Host "veeam.ps.$key -> $($doc.Path)"
    }
    if (!$g.TimeoutDoc) { Add-ConfigLine $main 'Timeout=30' }
    elseif ($g.Settings.Timeout -notmatch '^\d+$') { throw 'Timeout dinamico. Configura Timeout=30 en el agente.' }
    elseif ($g.Settings.Timeout -ne '30') {
        $g.TimeoutDoc.Text = $g.TimeoutDoc.Text -replace '(?im)^(\uFEFF?)[ \t]*Timeout[ \t]*=[^\r\n]*','$1Timeout=30'
    }
    $g.Destination = $dest
    $g.Changes = @($g.Files.Values | Where-Object { $_.Text -cne $_.Original })
    Write-Host "Colector -> $dest"
    Write-Host "Timeout actual: $($g.Settings.Timeout) -> 30 s. Configuraciones a modificar: $($g.Changes.Count)"
    $g
}

function Get-RuntimeInfo([string]$Path) {
    $default = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if ($Path) { $Path = Resolve-LocalFilePath $Path }
    else {
        $Path = $default
        if (![IO.File]::Exists($Path)) {
            $installed = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\PowerShellCore\InstalledVersions\*' -ErrorAction SilentlyContinue |
                Where-Object { $_.InstallLocation -and $_.SemanticVersion -match '^7\.\d+\.\d+$' } |
                Sort-Object { [version]$_.SemanticVersion } -Descending | Select-Object -First 1
            if ($installed) { $Path = Resolve-LocalFilePath (Join-Path $installed.InstallLocation 'pwsh.exe') }
        }
    }
    $version = $null
    if ([IO.File]::Exists($Path)) {
        if ([IO.Path]::GetFileName($Path) -ine 'pwsh.exe') { throw 'Usa -PowerShellPath con la ruta completa de pwsh.exe.' }
        $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
        try {
            $reader.BaseStream.Position=60
            $reader.BaseStream.Position=$reader.ReadInt32()+4
            if ($reader.ReadUInt16() -eq 0x8664 -and $v.ProductVersion -notmatch 'preview|rc\.') {
                $version = [version]::new($v.ProductMajorPart,$v.ProductMinorPart,$v.ProductBuildPart)
            }
        } finally { $reader.Dispose() }
    }
    [pscustomobject]@{Path=$Path;Version=$version;Ready=($version -ge [version]'7.6.3')}
}

function Install-PowerShellPackage([string]$Path) {
    $file = Resolve-LocalFilePath $Path
    if ($file -notmatch '\\PowerShell-(7\.\d+\.\d+)-win-x64\.msi$' -or [version]$Matches[1] -lt [version]'7.6.3') {
        throw 'Usa el MSI oficial PowerShell-7.x.y-win-x64.msi (7.6.3 o posterior).'
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $file
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') {
        throw 'Firma de Microsoft no verificada.'
    }
    $msi = New-Object -ComObject WindowsInstaller.Installer
    $db = $msi.OpenDatabase($file,0)
    $view = $db.OpenView("SELECT ``Value`` FROM ``Property`` WHERE ``Property``='ProductName'")
    $view.Execute()
    $product = $view.Fetch().StringData(1)
    $view.Close()
    if ($product -notmatch '^PowerShell 7(\.|\s|$)') { throw 'El MSI no contiene PowerShell 7.' }
    $p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList "/i `"$file`" /qn /norestart" -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -eq 3010) { throw 'PowerShell instalado. Reinicia en una ventana de mantenimiento y repite.' }
    if ($p.ExitCode -ne 0) { throw "Error de instalacion MSI $($p.ExitCode)" }
}

function Get-CertHash($Certificate) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($Certificate.RawData)).Replace('-','') }
    finally { $sha.Dispose() }
}

# An account that already trusts VBR can read its certificate through
# Get-VBRSecurityOptions. On a fresh host, only consider an unambiguous
# Veeam server certificate with a private key in a machine store.
function Find-MachinePin {
    $now = Get-Date
    $pins = foreach ($dir in 'Cert:\LocalMachine\My','Cert:\LocalMachine\Veeam Backup and Replication') {
        if (!(Test-Path -LiteralPath $dir)) { continue }
        foreach ($cert in (Get-ChildItem -LiteralPath $dir)) {
            if ($cert.HasPrivateKey -and $cert.Subject -eq 'CN=Veeam Backup Server Certificate' -and
                $cert.NotBefore -le $now -and $cert.NotAfter -gt $now) {
                Get-CertHash $cert
            }
        }
    }
    $unique = @($pins | Sort-Object -Unique)
    if ($unique.Count -eq 1) { return $unique[0] }
}

function Resolve-InstallerPin([string]$Configured,[string]$Requested,[string]$FromVbr) {
    foreach ($hash in $Requested,$Configured,$FromVbr) {
        if ($hash -and $hash -notmatch '\A[0-9A-Fa-f]{64}\z') { throw 'Huella TLS incorrecta.' }
    }
    if ($Requested) { return $Requested.ToUpperInvariant() }
    if ($Configured) { return $Configured.ToUpperInvariant() }
    if ($FromVbr) { return $FromVbr.ToUpperInvariant() }
    return Find-MachinePin
}

function Confirm-LocalCertificate($Plan) {
    if (!$Plan.Pin) { return }
    if ((Get-FileHash -LiteralPath $Plan.Destination -Algorithm SHA256).Hash -ne $CollectorHash) {
        throw 'El colector instalado no coincide con el paquete.'
    }
    $answer = & $Plan.Runtime -NoLogo -NoProfile -NonInteractive -File $Plan.Destination -CheckCertificate -TrustSha256 $Plan.Pin
    if ($LASTEXITCODE -ne 0 -or $answer -is [array] -or $answer -ne 'TLS_OK') {
        throw 'TLS: no se pudo verificar 127.0.0.1:443. Revisa la validez y SHA-256 del certificado de VBR antes de actualizar la confianza.'
    }
    Write-Host '[OK] Certificado local comprobado. Falta validar la cuenta del servicio.'
}

function Test-ProtectedPath([string]$Path) {
    # A writable script or user parameter executed by a privileged agent is unsafe.
    $p = $Path
    while ($p -and !(Test-Path -LiteralPath $p)) { $p = [IO.Path]::GetDirectoryName($p) }
    if (!$p) { throw "Ruta desconocida: $Path" }
    $item = Get-Item -LiteralPath $p -Force
    $mask = [int][Security.AccessControl.FileSystemRights]'Write,Delete,ChangePermissions,TakeOwnership,DeleteSubdirectoriesAndFiles'
    foreach ($rule in (Get-Acl -LiteralPath $p).GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -in 'S-1-1-0','S-1-5-11','S-1-5-32-545','S-1-5-4' -and
            !($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -and ([int]$rule.FileSystemRights -band $mask)) {
            throw "Ruta con escritura para usuarios generales: $p. Restringe los permisos antes de instalar."
        }
    }
    while ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Revisa el enlace o punto de montaje: $($item.FullName)" }
        if ($item -is [IO.DirectoryInfo]) { $item=$item.Parent } else { $item=$item.Directory }
    }
}

function New-BackupDirectory {
    $parent = Join-Path $env:ProgramFiles 'CiberStorm\VeeamZabbix\Backups'
    Test-ProtectedPath $parent
    $path = Join-Path $parent ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($path) | Out-Null
    $acl = Get-Acl -LiteralPath $path
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($id in 'S-1-5-18','S-1-5-32-544') {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($id),'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    Set-Acl -LiteralPath $path -AclObject $acl
    $path
}

function Test-AgentConfig($Agent) {
    $null = & $Agent.Exe -c $Agent.Config -T 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Zabbix rechazo la configuracion (-T). Revisa $($Agent.Config)" }
}

function Restart-SelectedAgent($Agent) {
    $svc = Get-Service | Where-Object Name -eq $Agent.Name
    if (!$svc) { throw 'Servicio no encontrado.' }
    if ($svc.Status -eq 'Stopped') { Start-Service -InputObject $svc }
    else { Restart-Service -InputObject $svc }
    $svc.WaitForStatus('Running',[timespan]::FromSeconds(30))
    Start-Sleep -Seconds 2
    $svc.Refresh()
    if ($svc.Status -ne 'Running') { throw 'El agente se ha detenido durante el arranque.' }
}

function Save-AgentPlan($Agent,$Plan,$NeedsScript) {
    $edits = @($Plan.Changes)
    if ($NeedsScript) { $edits = @(@{Path=$Plan.Destination;Script=$true}) + $edits }
    $backup = $null
    $records = @()
    if ($edits.Count) {
        $backup = New-BackupDirectory
        Write-Host "Copia de seguridad: $backup"
        foreach ($edit in $edits) {
            $prior = $null
            if ([IO.File]::Exists($edit.Path)) {
                if (!$edit.Script -and $null -eq $edit.Original) { throw 'Otro proceso ha creado el fichero de configuracion.' }
                $prior = Join-Path $backup ("file-"+$records.Count+'.bak')
                [IO.File]::Copy($edit.Path,$prior)
                if (!$edit.Script -and ($Utf8.GetString([IO.File]::ReadAllBytes($prior)) -cne $edit.Original)) {
                    throw 'La configuracion cambio desde la lectura inicial. Repite el diagnostico.'
                }
            } elseif (!$edit.Script -and $null -ne $edit.Original) { throw 'Ha desaparecido una configuracion.' }
            $records += [pscustomobject]@{Path=$edit.Path;Backup=$prior}
        }
        [IO.File]::WriteAllText((Join-Path $backup 'manifest.json'),(ConvertTo-Json -InputObject $records),$Utf8)
    }
    $written = 0
    $restart = $false
    try {
        foreach ($edit in $edits) {
            $parent = [IO.Path]::GetDirectoryName($edit.Path)
            [IO.Directory]::CreateDirectory($parent) | Out-Null
            $record = $records[$written]
            if ($record.Backup) {
                if ((Get-FileHash -LiteralPath $record.Backup).Hash -ne (Get-FileHash -LiteralPath $edit.Path).Hash) {
                    throw 'El archivo ha cambiado durante la instalacion.'
                }
            } elseif ([IO.File]::Exists($edit.Path)) { throw 'Otro proceso ha creado el archivo.' }
            $written++
            if ($edit.Script) {
                $bytes = [IO.File]::ReadAllBytes($Collector)
                [IO.File]::WriteAllBytes($edit.Path,$bytes)
                if ((Get-FileHash -LiteralPath $edit.Path -Algorithm SHA256).Hash -ne $CollectorHash) { throw 'Colector alterado durante la copia.' }
                Unblock-File -LiteralPath $edit.Path
            } else { [IO.File]::WriteAllText($edit.Path,$edit.Text,$Utf8) }
        }
        Confirm-LocalCertificate $Plan
        Test-AgentConfig $Agent
        if ($Plan.Changes.Count) {
            $restart = $true
            Restart-SelectedAgent $Agent
        }
    } catch {
        $cause = $_
        $failed = @()
        for ($i=$written-1; $i -ge 0; $i--) {
            $r=$records[$i]
            try {
                if ($r.Backup) { [IO.File]::Copy($r.Backup,$r.Path,$true) }
                elseif ([IO.File]::Exists($r.Path)) { [IO.File]::Delete($r.Path) }
            } catch { $failed += $r.Path }
        }
        if ($restart) { try { Restart-SelectedAgent $Agent } catch { $failed += $Agent.Name } }
        if ($failed) { throw "Recuperacion incompleta: $failed. Revisa $backup. Error original: $cause" }
        throw $cause
    }
}

function Read-AgentValue([int]$Port,[ValidateSet('veeam.ps.metrics','veeam.ps.inventory')][string]$Key) {
    # Zabbix 7.4 passive item protocol. Never send credentials or open a remote endpoint.
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $client.ReceiveTimeout = 35000
        $client.SendTimeout = 3000
        $client.Connect([Net.IPAddress]::Loopback,$Port)
        $stream = $client.GetStream()
        $payload = $Utf8.GetBytes('{"request":"passive checks","data":[{"key":"'+$Key+'","timeout":30}]}')
        $header = [byte[]](@(90,66,88,68,1)+[BitConverter]::GetBytes([long]$payload.Length))
        $stream.Write($header,0,13)
        $stream.Write($payload,0,$payload.Length)
        $reader = [IO.BinaryReader]::new($stream)
        if ($reader.ReadUInt32() -ne 0x4458425A -or $reader.ReadByte() -ne 1) { throw 'Cabecera inesperada.' }
        $length = $reader.ReadInt64()
        if ($length -lt 2 -or $length -gt 16777216) { throw 'Longitud inesperada.' }
        $bytes = $reader.ReadBytes([int]$length)
        if ($bytes.Length -ne $length) { throw 'Respuesta incompleta.' }
        $packet = $Utf8.GetString($bytes) | ConvertFrom-Json
        if (!$packet.data[0].value) { throw 'Sin valor.' }
        $packet.data[0].value | ConvertFrom-Json
    } finally { $client.Dispose() }
}

function Test-ServiceResults($Agent,$Settings) {
    $servers = $Settings.Server -split '\s*,\s*'
    $tls = $Settings.TLSAccept -split '\s*,\s*'
    if (('127.0.0.1' -notin $servers -and 'localhost' -notin $servers) -or
        ($Settings.TLSAccept -and 'unencrypted' -notin $tls) -or $Settings.StartAgents -eq '0') {
        return $false
    }
    $port = if ($Settings.ListenPort) { [int]$Settings.ListenPort } else { 10050 }
    $pidAgent = (Get-CimInstance Win32_Service | Where-Object Name -eq $Agent.Name).ProcessId
    $listener = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalAddress -in '0.0.0.0','127.0.0.1','::' -and $_.OwningProcess -eq $pidAgent }
    if (!$listener) { return $false }
    $ok = $true
    foreach ($key in 'veeam.ps.metrics','veeam.ps.inventory') {
        try {
            $r = Read-AgentValue $port $key
            if ($r.script_version -ne $Release -or $r.error -or $null -eq $r.error) { throw 'Error del colector.' }
            if ($key -eq 'veeam.ps.metrics') {
                if ($r.veeam.powershell.connected -ne $true -or $null -eq $r.jobs.data -or $null -eq $r.repositories.data) { throw 'Faltan datos.' }
                Write-Host "[OK] $key. Licencia $($r.license.status), trabajos $($r.summary.jobs_total), repositorios $($r.summary.repositories_total)"
            } else {
                if (!$r.inventory.sampled -or $null -eq $r.inventory.data) { throw 'Falta el inventario.' }
                Write-Host "[OK] $key. VM: $($r.inventory.data.Count)"
            }
        } catch {
            Write-Warning "No se pudo validar $key. Revisa Test > Get value en Zabbix."
            $ok = $false
        }
    }
    $ok
}

function Invoke-VeeamSetup {
    Write-Host "CiberStorm | Veeam Zabbix $Release"
    if (![Environment]::Is64BitProcess -or $env:OS -ne 'Windows_NT') { throw 'Ejecuta PowerShell x64 en Windows.' }
    if (!$CheckOnly -and !([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Para instalar abre PowerShell x64 como administrador.'
    }
    if ((Get-FileHash -LiteralPath $Collector -Algorithm SHA256).Hash -ne $CollectorHash) {
        throw 'El SHA256 del colector no coincide. Vuelve a descargar el paquete oficial.'
    }
    $services = @(Get-CimInstance Win32_Service -Property Name,State,StartName,PathName)
    $agent = Select-AgentInstance @(Get-AgentInstances $services) $ServiceName
    Write-Host "Servicio: $($agent.Name) [$($agent.State)] - $($agent.Account)"
    Write-Host "Agente: $($agent.Exe)"
    Write-Host "Configuracion: $($agent.Config)"
    $runtime = Get-RuntimeInfo $PowerShellPath
    $plan = New-AgentPlan $agent $runtime.Path $IncludeDirectory $TrustSha256
    $blockers = @()
    $vbr = $services | Where-Object Name -eq 'VeeamBackupSvc'
    if ($vbr.State -ne 'Running') { $blockers += 'No se encuentra VeeamBackupSvc en ejecucion.' }
    elseif ($vbr.PathName -match '^"?([^"]+?\.exe)"?(?:\s|$)') {
        $file = [Environment]::ExpandEnvironmentVariables($Matches[1])
        if ([IO.File]::Exists($file)) {
            $build = [Diagnostics.FileVersionInfo]::GetVersionInfo($file).ProductVersion
            Write-Host "Version del servicio Veeam: $build"
            if ($build -match '^\d+\.' -and $build -notmatch '^13\.2(\.|$)') { $blockers += 'Este instalador es para VBR 13.2.' }
        } else { Write-Warning 'No se pudo leer la version del servicio VBR.' }
    }
    $module = Get-Module -ListAvailable -Name Veeam.Backup.PowerShell | Sort-Object Version -Descending | Select-Object -First 1
    $manifest = Join-Path $env:ProgramFiles 'Veeam\Backup and Replication\Console\Veeam.Backup.PowerShell\Veeam.Backup.PowerShell.psd1'
    if ($module) { Write-Host "Modulo Veeam $($module.Version) en $($module.Path)" }
    elseif (Test-Path -LiteralPath $manifest -PathType Leaf) { Write-Host "Manifiesto: $manifest" }
    else { $blockers += 'Falta Veeam.Backup.PowerShell. Instala la consola de VBR 13.2.' }
    if ($agent.State -ne 'Running') { $blockers += 'Inicia el agente seleccionado antes de instalar.' }
    if ($plan.Pin) { Write-Host 'TLS: se comprobara la huella seleccionada antes de aplicar el reinicio.' }
    else { Write-Host 'TLS automatico: la huella se resolvera al instalar. El plan puede requerir actualizar las dos claves y reiniciar.' }
    $needsScript = ![IO.File]::Exists($plan.Destination) -or
        (Get-FileHash -LiteralPath $plan.Destination).Hash -ne $CollectorHash -or
        [bool](Get-Item -LiteralPath $plan.Destination -Stream Zone.Identifier -ErrorAction SilentlyContinue)
    if ($needsScript -and !$plan.Scripts.Count -and [IO.File]::Exists($plan.Destination)) {
        $oldText = [IO.File]::ReadAllText($plan.Destination)
        if ($oldText -notmatch 'script_version\s*=\s*["'']0\.[1-4]\.\d+["'']' -or $oldText -notmatch 'Veeam\.Backup\.PowerShell') {
            $blockers += 'Existe un script sin identificar en el destino. Revisa la ruta antes de instalar.'
        }
    }
    $restartInfo = if ($plan.Changes.Count) { 'Si' } elseif (!$plan.Pin) { 'Depende del descubrimiento TLS' } else { 'No' }
    Write-Host "Copiar o desbloquear el colector: $needsScript. Reinicio previsto: $restartInfo"
    Write-Host "PowerShell x64: $($runtime.Path) $($runtime.Version)"
    if (!$runtime.Ready -and ($CheckOnly -or !$PowerShellMsi)) {
        $blockers += 'Se requiere PowerShell 7.6.3+ x64. Para instalarlo usa -PowerShellMsi con un MSI de Microsoft.'
    }
    $paths = @($agent.Exe,$runtime.Path,$plan.Destination) + @($plan.Files.Keys)
    foreach ($path in ($paths | Sort-Object -Unique)) {
        Test-ProtectedPath $path
        if ([IO.File]::Exists($path)) { Test-ProtectedPath ([IO.Path]::GetDirectoryName($path)) }
    }
    if ($blockers.Count) { throw ($blockers -join ' ') }
    if ($CheckOnly) {
        Write-Host '[CheckOnly] Diagnostico estatico finalizado sin cambios. Conexion del servicio pendiente de prueba.'
        return
    }
    if (!$runtime.Ready) {
        Install-PowerShellPackage $PowerShellMsi
        $runtime = Get-RuntimeInfo $PowerShellPath
        if (!$runtime.Ready) { throw 'PowerShell no disponible tras instalar. Revisa -PowerShellPath.' }
        $plan = New-AgentPlan $agent $runtime.Path $IncludeDirectory $TrustSha256
    }
    $fromVbr = Read-VbrTrustedPin $runtime.Path
    $pin = Resolve-InstallerPin $plan.Pin $TrustSha256 $fromVbr
    if ($pin) {
        if ($fromVbr -and $pin -ne $fromVbr) { throw 'La huella y VBR no coinciden. Verifica la renovacion antes de cambiar -TrustSha256.' }
        Write-Host "TLS: SHA-256 local seleccionada $pin"
        if ($plan.Pin -ne $pin) {
            $updated = New-AgentPlan $agent $runtime.Path $IncludeDirectory $pin
            if ($updated.Destination -ne $plan.Destination -or $updated.Files.Count -ne $plan.Files.Count) { throw 'Las rutas del agente han cambiado. Repite el diagnostico.' }
            foreach ($path in $updated.Files.Keys) {
                if (!$plan.Files.Contains($path) -or $plan.Files[$path].Original -cne $updated.Files[$path].Original) {
                    throw 'La configuracion cambio durante el descubrimiento TLS. Repite el diagnostico.'
                }
            }
            $plan = $updated
        }
    } else {
        Write-Warning 'Sin referencia TLS segura. Se utilizara la validacion nativa de Veeam. Si falla, repite desde una cuenta con acceso a VBR o indica -TrustSha256.'
    }
    Save-AgentPlan $agent $plan $needsScript
    Write-Host '[OK] Archivos y configuracion del agente validados.'
    try { $verified = Test-ServiceResults $agent $plan.Settings } catch { $verified = $false }
    if (!$verified) {
        Write-Warning '[PENDIENTE] Verifica veeam.ps.metrics y veeam.ps.inventory desde el servidor o proxy autorizado. No se ha ampliado el acceso local.'
        exit 2
    }
    Write-Host '[OK] Ambas claves verificadas en el servicio.'
}

function Read-VbrTrustedPin([string]$RuntimePath) {
    $probe = {
        $ErrorActionPreference = 'Stop'
        if (![Environment]::Is64BitProcess -or $PSVersionTable.PSVersion -lt [version]'7.6.3' -or
            (Get-ExecutionPolicy) -in 'Restricted','AllSigned') { exit 1 }
        $m = Get-Module -ListAvailable Veeam.Backup.PowerShell | Sort-Object Version -Descending | Select-Object -First 1
        $path = if ($m) { $m.Path } else { Join-Path $env:ProgramFiles 'Veeam\Backup and Replication\Console\Veeam.Backup.PowerShell\Veeam.Backup.PowerShell.psd1' }
        Import-Module $path -DisableNameChecking
        Get-Command Connect-VBRServer,Get-VBRJob,Get-VBRSecurityOptions -ErrorAction Stop | Out-Null
        $opened = $false
        try {
            Connect-VBRServer -Server localhost -Timeout 10 -ErrorAction Stop | Out-Null
            $opened = $true
            $hash = [string](Get-VBRSecurityOptions -ErrorAction Stop).Certificate.ThumbprintSha256
            if ($hash -match '\A[0-9a-f]{64}\z') { Write-Output ('VBR_SHA256='+$hash) }
        } catch {
            # No interactive confirmation. An existing pin, explicit pin or
            # local machine certificate may still be available.
            Write-Output 'VBR_UNAVAILABLE'
        } finally {
            if ($opened) { Disconnect-VBRServer -ErrorAction SilentlyContinue | Out-Null }
        }
        exit 0
    }
    $result = @(& $RuntimePath -NoLogo -NoProfile -NonInteractive -Command ($probe.ToString()))
    if ($LASTEXITCODE) { throw 'Comprueba la directiva de firma, PowerShell x64 y el modulo Veeam de la consola.' }
    $refs = @($result | Where-Object { $_ -match '^VBR_SHA256=[0-9a-f]{64}$' })
    if ($refs.Count -eq 1) { return $refs[0].Substring('VBR_SHA256='.Length) }
}

if ($MyInvocation.InvocationName -ne '.') { Invoke-VeeamSetup }
