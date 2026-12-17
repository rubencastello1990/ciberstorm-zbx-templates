# PowerShell 7 x64. Exercise the real certificate callback on loopback.
# No trust store changes. Windows Schannel needs a temporary key container.
$ErrorActionPreference = 'Stop'
$collector = Join-Path $PSScriptRoot '../Veeam-v13/scripts/veeam-ps-metrics.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($collector,[ref]$null,[ref]$null)
$fn = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-VbrLoopbackCertificate'},$false)
. ([scriptblock]::Create($fn.Extent.Text))

function Test-Handshake([int]$Start,[int]$End,[bool]$Match,[bool]$ExpectedResult) {
    $rsa = [Security.Cryptography.RSA]::Create(2048)
    $req = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=VBR-Test',$rsa,'SHA256',[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $now = [DateTimeOffset]::UtcNow
    $leaf = $req.CreateSelfSigned($now.AddDays($Start),$now.AddDays($End))
    if ($IsWindows) {
        $pfx = $leaf.Export([Security.Cryptography.X509Certificates.X509ContentType]::Pfx)
        $leaf.Dispose()
        $leaf = [Security.Cryptography.X509Certificates.X509CertificateLoader]::LoadPkcs12($pfx,'')
        [Array]::Clear($pfx,0,$pfx.Length)
    }
    $pin = $leaf.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256)
    if (!$Match) { $pin = '0'*64 }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    $listener.Start()
    $server = [PowerShell]::Create()
    try {
        $null = $server.AddScript({
            param($ln,$cert)
            $client = $ln.AcceptTcpClient()
            $client.ReceiveTimeout = 5000
            $stream = [Net.Security.SslStream]::new($client.GetStream())
            try { $stream.AuthenticateAsServer($cert) }
            finally { $stream.Dispose(); $client.Dispose() }
        }).AddArgument($listener).AddArgument($leaf)
        $op = $server.BeginInvoke()
        $ok = Test-VbrLoopbackCertificate -Expected $pin -Port $listener.LocalEndpoint.Port
        if ($ok -ne $ExpectedResult) { throw "TLS mismatch: start=$Start end=$End match=$Match result=$ok" }
        if (!$op.AsyncWaitHandle.WaitOne(6000)) { throw 'TLS listener timed out' }
        $null = $server.EndInvoke($op)
        if ($ExpectedResult -and $server.HadErrors) { throw $server.Streams.Error[0] }
    }
    finally { $listener.Stop(); $server.Dispose(); $leaf.Dispose(); $rsa.Dispose() }
}
Test-Handshake -2 2 $true $true
Test-Handshake -2 2 $false $false
Test-Handshake -3 -1 $true $false
Test-Handshake 1 3 $true $false
Write-Output 'OK: TLS loopback verification, wrong hash, expiration and future validity'
