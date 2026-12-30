# Setup supplies a pinned, same-user process verified against the old installation.
# The controller serves one request per socket. Check the actual server end of
# each connection before sending data, even if another process reuses the port.
function Invoke-ControlExitRequest {
    param([Diagnostics.Process]$Process, [int]$Port, [byte[]]$Token)

    $Client = [Net.Sockets.TcpClient]::new()
    try {
        if (-not $Client.ConnectAsync([Net.IPAddress]::Loopback, $Port).Wait(2000)) { throw 'Connection timed out.' }
        $PeerPort = $Client.Client.LocalEndPoint.Port
        $Filter = "LocalAddress = '127.0.0.1' AND LocalPort = $Port AND OwningProcess = $($Process.Id)"
        $Sockets = @(Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetTCPConnection `
            -Filter $Filter -OperationTimeoutSec 3 -ErrorAction Stop)
        $Peer = @($Sockets | Where-Object {
            $_.State -eq 5 -and $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq $PeerPort
        })
        if ($Process.HasExited -or 2 -notin $Sockets.State -or $Peer.Count -ne 1) { throw 'Unverified socket.' }

        # A direct loopback socket cannot follow redirects or use a system proxy.
        $Stream = $Client.GetStream()
        $Stream.WriteTimeout = 2000
        $Endpoint = "127.0.0.1:$Port"
        $Head = if ($Token) {
            "POST /api/v1/shutdown HTTP/1.1`r`nHost: $Endpoint`r`nOrigin: http://$Endpoint`r`n" +
            "Content-Type: application/json`r`nContent-Length: 2`r`nX-GPUmates-Control: 1`r`nX-GPUmates-Control-Token: "
        }
        else { "GET /health HTTP/1.1`r`nHost: $Endpoint`r`n`r`n" }
        $Bytes = [Text.Encoding]::ASCII.GetBytes($Head)
        $Stream.Write($Bytes, 0, $Bytes.Length)
        if ($Token) {
            $Stream.Write($Token, 0, $Token.Length)
            $Stream.Write([Text.Encoding]::ASCII.GetBytes("`r`n`r`n{}"), 0, 6)
        }
        $Reader = [IO.StreamReader]::new($Stream, [Text.Encoding]::UTF8)
        $Read = $Reader.ReadToEndAsync()
        if (-not $Read.Wait(4000)) { throw 'The Control Center is busy.' }
        $Parts = $Read.Result -split "`r`n`r`n", 2
        if ($Parts.Count -ne 2 -or $Parts[0] -notmatch '^HTTP/1\.1 200 ') { throw 'Request rejected.' }
        return $Parts[1] | ConvertFrom-Json -ErrorAction Stop
    }
    finally { $Client.Dispose() }
}

function Request-ControlCenterExit {
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Process,
        [Parameter(Mandatory)][ValidateRange(1024, 65535)][int]$Port
    )

    if ($Process.HasExited) { return $true }
    $Token = $null
    try {
        $Path = Join-Path $env:LOCALAPPDATA 'GPUmates\Coordinator\control-session.dpapi'
        $File = [IO.FileInfo]::new($Path)
        if (-not $File.Exists -or $File.Length -gt 16384 -or ($File.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            return $false
        }
        $Session = [IO.File]::ReadAllLines($Path)
        if ($Session.Length -ne 4 -or $Session[0] -cne 'GPUmatesControlSessionV1') { return $false }
        $Health = Invoke-ControlExitRequest -Process $Process -Port $Port
        if ($Health.status -cne 'ok' -or $Health.sessionId -cne [Guid]::ParseExact($Session[1], 'D').ToString('D')) {
            return $false
        }
        # Match the launcher's two supported formats for this user's session.
        $Scope = if ($Session[2] -ceq 'CurrentUser') { 'CurrentUser' }
                 elseif ($Session[2] -ceq 'LocalMachineAcl') { 'LocalMachine' }
                 else { return $false }
        Add-Type -AssemblyName System.Security -ErrorAction Stop
        $Hash = [Security.Cryptography.SHA256]::Create()
        try { $Entropy = $Hash.ComputeHash([Text.Encoding]::UTF8.GetBytes('GPUmates Coordinator browser session schema 1')) }
        finally { $Hash.Dispose() }
        $Token = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($Session[3]), $Entropy, $Scope)
        if ([Text.Encoding]::ASCII.GetString($Token) -cnotmatch '\A[A-Za-z0-9+/]{43}=\z') { return $false }
        $Response = Invoke-ControlExitRequest -Process $Process -Port $Port -Token $Token
        return $Response.ok -eq $true -and $Process.WaitForExit(5000)
    }
    catch {
        # Do not expose a session value or interrupt a pending controller operation.
        return $Process.HasExited
    }
    finally {
        if ($null -ne $Token) { [Array]::Clear($Token, 0, $Token.Length) }
    }
}
