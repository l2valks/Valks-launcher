$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'VALKS PROXY - ne zatvaryai dokato igrash'
$cfg = @{}
try { $cfgPath = Join-Path $PSScriptRoot 'valks-config.json'; if (Test-Path $cfgPath) { (Get-Content $cfgPath -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } } } catch { }
$routes = @()
if ($cfg['proxyLoginHost']) { $routes += @{ LocalPort = 2106; RemoteHost = [string]$cfg['proxyLoginHost']; RemotePort = [int]$cfg['proxyLoginPort']; Name = 'LOGIN' } }
if ($cfg['proxyGameHost'])  { $routes += @{ LocalPort = 7777; RemoteHost = [string]$cfg['proxyGameHost'];  RemotePort = [int]$cfg['proxyGamePort'];  Name = 'GAME' } }
if (-not ('ValksProxy' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Sockets;
using System.Threading;
public static class ValksProxy
{
    public static void Start(int localPort, string remoteHost, int remotePort, string name)
    {
        TcpListener listener = new TcpListener(IPAddress.Loopback, localPort);
        listener.Start();
        Console.WriteLine(name + " proxy: 127.0.0.1:" + localPort + " -> " + remoteHost + ":" + remotePort);
        Thread acceptThread = new Thread(delegate()
        {
            while (true)
            {
                TcpClient client = null;
                try
                {
                    client = listener.AcceptTcpClient();
                    TcpClient captured = client;
                    Thread handleThread = new Thread(delegate() { Handle(captured, remoteHost, remotePort, name); });
                    handleThread.IsBackground = true;
                    handleThread.Start();
                }
                catch (Exception ex)
                {
                    Console.WriteLine(name + " accept error: " + ex.Message);
                    if (client != null) client.Close();
                    Thread.Sleep(500);
                }
            }
        });
        acceptThread.IsBackground = true;
        acceptThread.Start();
    }
    private static void Pump(NetworkStream from, NetworkStream to)
    {
        byte[] buffer = new byte[8192];
        try
        {
            int read;
            while ((read = from.Read(buffer, 0, buffer.Length)) > 0)
            {
                to.Write(buffer, 0, read);
                to.Flush();
            }
        }
        catch { }
    }
    private static void Handle(TcpClient client, string remoteHost, int remotePort, string name)
    {
        TcpClient remote = new TcpClient();
        try
        {
            remote.Connect(remoteHost, remotePort);
            Console.WriteLine(name + " connected.");
            NetworkStream clientStream = client.GetStream();
            NetworkStream remoteStream = remote.GetStream();
            Thread up = new Thread(delegate() { Pump(clientStream, remoteStream); });
            up.IsBackground = true;
            up.Start();
            Pump(remoteStream, clientStream);
        }
        catch (Exception ex)
        {
            Console.WriteLine(name + " error: " + ex.Message);
        }
        finally
        {
            try { client.Close(); } catch { }
            try { remote.Close(); } catch { }
            Console.WriteLine(name + " disconnected.");
        }
    }
}
'@
}
Write-Host 'VALKS FOREVER proxy startira...'
foreach ($r in $routes) {
    try {
        [ValksProxy]::Start($r.LocalPort, $r.RemoteHost, $r.RemotePort, $r.Name)
    } catch {
        Write-Host ("GRESHKA " + $r.Name + " port " + $r.LocalPort + ": " + $_.Exception.Message)
        Write-Host 'Veroyatno portat e zaet ot drug server/launcher. Zatvori go i opitai pak.'
    }
}
Write-Host 'Proxy raboti. NE zatvaryai tozi prozorec dokato igrash!'
while ($true) { Start-Sleep -Seconds 3600 }
