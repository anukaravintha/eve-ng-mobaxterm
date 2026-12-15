[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$packageDir = $PSScriptRoot
$logPath = Join-Path $packageDir 'Install-MobaXtermTelnet.log'

function Write-InstallLog {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Message
}

function Set-HkcuValue {
    param(
        [Parameter(Mandatory = $true)][string]$SubKey,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value
    )
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($SubKey)
    if ($null -eq $key) { throw "Could not create HKCU registry key: $SubKey" }
    try {
        $key.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::String)
    }
    finally { $key.Dispose() }
}

function Find-MobaXterm {
    $candidates = New-Object 'System.Collections.Generic.List[string]'

    foreach ($view in @([Microsoft.Win32.RegistryView]::Registry64, [Microsoft.Win32.RegistryView]::Registry32)) {
        foreach ($hive in @([Microsoft.Win32.RegistryHive]::CurrentUser, [Microsoft.Win32.RegistryHive]::LocalMachine)) {
            $root = $null
            $key = $null
            try {
                $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
                $key = $root.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe')
                if ($key) {
                    $candidate = [string]$key.GetValue('')
                    if (-not [string]::IsNullOrWhiteSpace($candidate)) { $candidates.Add($candidate.Trim().Trim('"')) }
                }
            }
            catch { }
            finally {
                if ($key) { $key.Dispose() }
                if ($root) { $root.Dispose() }
            }
        }
    }

    if (${env:ProgramFiles(x86)}) { $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'Mobatek\MobaXterm\MobaXterm.exe')) }
    if ($env:ProgramFiles) { $candidates.Add((Join-Path $env:ProgramFiles 'Mobatek\MobaXterm\MobaXterm.exe')) }
    if ($env:LOCALAPPDATA) {
        $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Mobatek\MobaXterm\MobaXterm.exe'))
        $candidates.Add((Join-Path $env:LOCALAPPDATA 'MobaXterm\MobaXterm.exe'))
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $leaf = [IO.Path]::GetFileName($candidate)
            if ($leaf -match '^MobaXterm.*\.exe$') { return (Resolve-Path -LiteralPath $candidate).Path }
        }
    }

    # If MobaXterm is installed somewhere non-standard, let the user browse to it.
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = 'Select MobaXterm.exe'
    $dialog.Filter = 'MobaXterm executable (MobaXterm*.exe)|MobaXterm*.exe|Executable files (*.exe)|*.exe'
    $dialog.Multiselect = $false
    $dialog.CheckFileExists = $true
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            if ([IO.Path]::GetFileName($dialog.FileName) -match '^MobaXterm.*\.exe$') {
                return (Resolve-Path -LiteralPath $dialog.FileName).Path
            }
            throw 'The selected file name does not look like a MobaXterm executable.'
        }
    }
    finally { $dialog.Dispose() }
    throw 'MobaXterm.exe was not found. The installation was cancelled.'
}

try {
    if ($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSEdition -ne 'Desktop') {
        throw 'Please run this installer with Windows PowerShell 5.1 (powershell.exe), not PowerShell 7.'
    }
    if ([string]::IsNullOrWhiteSpace($packageDir) -or -not (Test-Path -LiteralPath $packageDir -PathType Container)) {
        throw "Could not determine the package folder from the script location: [$packageDir]"
    }

    $packageDir = [IO.Path]::GetFullPath($packageDir)
    $vncScript = Join-Path $packageDir 'mobaxterm_vnc.vbs'
    $telnetFallbackScript = Join-Path $packageDir 'mobaxterm_telnet.vbs'
    if (-not (Test-Path -LiteralPath $vncScript -PathType Leaf)) { throw "Missing package file: $vncScript" }
    if (-not (Test-Path -LiteralPath $telnetFallbackScript -PathType Leaf)) { throw "Missing package file: $telnetFallbackScript" }

    Write-InstallLog "Package directory: $packageDir"
    Write-InstallLog 'Locating MobaXterm...'
    $mobaExe = Find-MobaXterm
    Write-InstallLog "Found MobaXterm: $mobaExe"

    $exePath = Join-Path $packageDir 'MobaXtermTelnet.exe'
    if (Test-Path -LiteralPath $exePath) { Remove-Item -LiteralPath $exePath -Force }

    $mobaLiteral = $mobaExe.Replace('\', '\\').Replace('"', '\"')
    $source = @'
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;

[assembly: AssemblyTitle("MobaXterm Telnet")]
[assembly: AssemblyDescription("EVE-NG Telnet protocol launcher for MobaXterm")]
[assembly: AssemblyCompany("MobaXterm EVE-NG Integration")]
[assembly: AssemblyProduct("MobaXterm Telnet")]
[assembly: AssemblyVersion("1.2.0.0")]

internal static class MobaXtermTelnet
{
    private const string MobaPath = "__MOBA_PATH__";

    [STAThread]
    private static int Main(string[] args)
    {
        string logPath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "EVE-NG", "mobaxterm-telnet-native.log");
        try
        {
            if (args == null || args.Length == 0)
            {
                Log(logPath, "ERROR: No Telnet URL was supplied.");
                return 2;
            }

            string raw = args[0].Trim();
            Uri uri;
            if (!Uri.TryCreate(raw, UriKind.Absolute, out uri) ||
                !String.Equals(uri.Scheme, "telnet", StringComparison.OrdinalIgnoreCase))
            {
                Log(logPath, "ERROR: Invalid Telnet URL: " + raw);
                return 3;
            }

            string host = uri.Host;
            int port = uri.IsDefaultPort ? 23 : uri.Port;
            if (port <= 0) port = 23;
            if (String.IsNullOrWhiteSpace(host) || port < 1 || port > 65535)
            {
                Log(logPath, "ERROR: Invalid host or port in URL: " + raw);
                return 4;
            }
            if (!File.Exists(MobaPath))
            {
                Log(logPath, "ERROR: MobaXterm was not found: " + MobaPath);
                return 5;
            }

            IPAddress ip;
            string telnetHost = host;
            if (IPAddress.TryParse(host, out ip) && ip.AddressFamily == AddressFamily.InterNetworkV6)
                telnetHost = "[" + host + "]";

            string command = "telnet " + telnetHost + " " + port.ToString(CultureInfo.InvariantCulture);
            ProcessStartInfo info = new ProcessStartInfo();
            info.FileName = MobaPath;
            info.Arguments = "-newtab " + QuoteArgument(command);
            info.WorkingDirectory = Path.GetDirectoryName(MobaPath);
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.WindowStyle = ProcessWindowStyle.Hidden;
            Process.Start(info);
            Log(logPath, "Opened Telnet session: host=" + host + " port=" + port.ToString(CultureInfo.InvariantCulture));
            return 0;
        }
        catch (Exception ex)
        {
            Log(logPath, "ERROR: " + ex.ToString());
            return 1;
        }
    }

    private static string QuoteArgument(string value)
    {
        return "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    }

    private static void Log(string path, string message)
    {
        try
        {
            string folder = Path.GetDirectoryName(path);
            if (!Directory.Exists(folder)) Directory.CreateDirectory(folder);
            File.AppendAllText(path,
                DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) +
                " | " + message + Environment.NewLine);
        }
        catch { }
    }
}
'@
    $source = $source.Replace('__MOBA_PATH__', $mobaLiteral)

    Write-InstallLog 'Compiling the native, no-console Telnet application...'
    Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $exePath -OutputType WindowsApplication -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) { throw "The compiler did not create $exePath" }
    if ((Get-Item -LiteralPath $exePath).Length -lt 4096) { throw 'The generated Telnet application is unexpectedly small; compilation may have failed.' }
    Write-InstallLog "Created native Telnet application: $exePath"

    # Register MobaXterm path so the VNC/Telnet VBS fallback scripts can find it.
    Set-HkcuValue 'Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe' '' $mobaExe
    Set-HkcuValue 'Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe' 'Path' (Split-Path -Parent $mobaExe)

    # Register the native Telnet app as a Windows URL-protocol application.
    $progId = 'MobaXterm.Telnet'
    $progKey = 'Software\Classes\' + $progId
    Set-HkcuValue $progKey '' 'MobaXterm Telnet'
    Set-HkcuValue $progKey 'URL Protocol' ''
    Set-HkcuValue ($progKey + '\DefaultIcon') '' ($mobaExe + ',0')
    Set-HkcuValue ($progKey + '\shell\open\command') '' ('"' + $exePath + '" "%1"')

    $capKey = 'Software\MobaXtermTelnet\Capabilities'
    Set-HkcuValue $capKey 'ApplicationName' 'MobaXterm Telnet'
    Set-HkcuValue $capKey 'ApplicationDescription' 'Open EVE-NG Telnet consoles using MobaXterm.'
    Set-HkcuValue ($capKey + '\UrlAssociations') 'telnet' $progId
    Set-HkcuValue 'Software\RegisteredApplications' 'MobaXterm Telnet' $capKey

    # Add the app to the protocol's Open With list; Windows default choice remains user-controlled.
    $openWith = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Classes\telnet\OpenWithProgids')
    try { $openWith.SetValue($progId, [byte[]]@(), [Microsoft.Win32.RegistryValueKind]::None) }
    finally { $openWith.Dispose() }

    $notifySource = @'
using System;
using System.Runtime.InteropServices;
public static class MobaXtermShellNotify
{
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
'@
    try {
        Add-Type -TypeDefinition $notifySource -Language CSharp -ErrorAction Stop
        [MobaXtermShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    catch { Write-InstallLog ('Shell notification warning: ' + $_.Exception.Message) }

    Write-InstallLog 'SUCCESS: MobaXterm Telnet application created and registered.'
    Write-InstallLog 'Next: select "MobaXterm Telnet" for the TELNET link type in Windows Default Apps.'
    exit 0
}
catch {
    try { Write-InstallLog ('ERROR: ' + $_.Exception.ToString()) } catch { }
    Write-Error $_
    exit 1
}
