@echo off
setlocal
set "AD_NOPAUSE="
set "AD_SKIPPW="
set "AD_SKIPAUTOLOGON="
set "AD_SKIPVDD="
set "AD_SCRIPT_DIR=%~dp0"
for %%A in (%*) do (
    if /I "%%~A"=="--nopause" set "AD_NOPAUSE=1"
    if /I "%%~A"=="--skip-password" set "AD_SKIPPW=1"
    if /I "%%~A"=="--skip-autologon" set "AD_SKIPAUTOLOGON=1"
    if /I "%%~A"=="--skip-vdd" set "AD_SKIPVDD=1"
)
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$c = Get-Content -LiteralPath '%~f0' -Raw; $ps = ($c -split '(?m)^#__POWERSHELL_START__\r?$', 2)[1]; & ([scriptblock]::Create($ps))"
if %errorlevel% neq 0 (
    echo.
    echo [NAPAKA] Namestitev ni uspela. Preveri zgornje sporocilo.
    if not defined AD_NOPAUSE pause
    exit /b 1
)
echo.
echo [OK] Vse je pripravljeno za oddaljen dostop prek AnyDeska.
if not defined AD_NOPAUSE pause
exit /b 0

#__POWERSHELL_START__
$SkipPassword = ($env:AD_SKIPPW -eq '1')
$SkipAutoLogon = ($env:AD_SKIPAUTOLOGON -eq '1')
$SkipVdd = ($env:AD_SKIPVDD -eq '1')

$ErrorActionPreference = 'Stop'

function Find-AnyDeskExe {
    $candidates = @(
        'C:\Program Files (x86)\AnyDesk\AnyDesk.exe',
        'C:\Program Files\AnyDesk\AnyDesk.exe'
    )
    foreach ($p in $candidates) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

Write-Host '=== 1/7 Preverjanje in namestitev AnyDeska ===' -ForegroundColor Cyan
$adExe = Find-AnyDeskExe
if (-not $adExe) {
    $tmpInstaller = Join-Path $env:TEMP 'AnyDesk-Setup.exe'
    Write-Host 'Prenasam uradni AnyDesk namestitveni program...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
    Invoke-WebRequest -Uri 'https://download.anydesk.com/AnyDesk.exe' -OutFile $tmpInstaller -UseBasicParsing
    Write-Host 'Namescam AnyDesk kot Windows storitev...'
    $installDir = 'C:\Program Files (x86)\AnyDesk'
    $proc = Start-Process -FilePath $tmpInstaller -ArgumentList "--install `"$installDir`" --start-with-win --create-shortcuts --silent" -PassThru -Wait
    Remove-Item -LiteralPath $tmpInstaller -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    $adExe = Find-AnyDeskExe
    if (-not $adExe) {
        throw "AnyDesk se ni namestil v pricakovano mapo (exit code: $($proc.ExitCode))."
    }
} else {
    Write-Host "AnyDesk je ze namescen: $adExe"
}

Write-Host '=== 2/7 Nastavitev Windows storitve AnyDesk ===' -ForegroundColor Cyan
$svc = Get-Service -Name 'AnyDesk' -ErrorAction SilentlyContinue
if (-not $svc) {
    & $adExe --install 'C:\Program Files (x86)\AnyDesk' --start-with-win --silent | Out-Null
    Start-Sleep -Seconds 3
    $svc = Get-Service -Name 'AnyDesk' -ErrorAction SilentlyContinue
}
if ($svc) {
    Set-Service -Name 'AnyDesk' -StartupType Automatic
    if ($svc.Status -ne 'Running') {
        Start-Service -Name 'AnyDesk'
        Start-Sleep -Seconds 2
    }
    sc.exe failure AnyDesk reset= 86400 actions= restart/5000/restart/5000/restart/10000 | Out-Null
    Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name 'AnyDesk' -Value "`"$adExe`" --control"
    Write-Host "Storitev AnyDesk: $((Get-Service AnyDesk).Status) (Automatic + auto-recovery + Run autostart)"
} else {
    Write-Warning 'Storitve AnyDesk ni bilo mogoce najti. Preveri rocno v AnyDesk -> Install AnyDesk.'
}

Write-Host '=== 3/7 Nastavitev napajanja zaslona (proti crnemu zaslonu) ===' -ForegroundColor Cyan
powercfg /SETACVALUEINDEX SCHEME_CURRENT SUB_VIDEO VIDEOIDLE 0 | Out-Null
powercfg /SETDCVALUEINDEX SCHEME_CURRENT SUB_VIDEO VIDEOIDLE 0 | Out-Null
powercfg /S SCHEME_CURRENT | Out-Null
Write-Host 'Izklop zaslona nastavljen na: Nikoli (0s).'

Write-Host '=== 4/7 Nastavitev samodejnega prenosa RDP seje na konzolo ===' -ForegroundColor Cyan
$dir = 'C:\ProgramData\AutoConsoleOnRdpClose'
$scriptPath = Join-Path $dir 'keep-console.ps1'
$taskName = 'AutoConsoleOnRdpDisconnect'

New-Item -ItemType Directory -Path $dir -Force | Out-Null

$helperScript = @'
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class WtsSessionInfo {
    public int SessionId;
    public string StationName;
    public int State;
    public string UserName;
}

public static class WtsHelper {
    [DllImport("wtsapi32.dll", SetLastError = true)]
    static extern bool WTSEnumerateSessions(IntPtr hServer, int Reserved, int Version, out IntPtr ppSessionInfo, out int pCount);

    [DllImport("wtsapi32.dll")]
    static extern void WTSFreeMemory(IntPtr pMemory);

    [DllImport("wtsapi32.dll", SetLastError = true)]
    static extern bool WTSQuerySessionInformation(IntPtr hServer, int sessionId, int wtsInfoClass, out IntPtr ppBuffer, out int pBytesReturned);

    [StructLayout(LayoutKind.Sequential)]
    struct WTS_SESSION_INFO {
        public int SessionID;
        public IntPtr pWinStationName;
        public int State;
    }

    public static WtsSessionInfo[] GetSessions() {
        var list = new List<WtsSessionInfo>();
        IntPtr pInfo = IntPtr.Zero;
        int count = 0;
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out pInfo, out count)) {
            return list.ToArray();
        }
        try {
            int size = Marshal.SizeOf(typeof(WTS_SESSION_INFO));
            for (int i = 0; i < count; i++) {
                var si = (WTS_SESSION_INFO)Marshal.PtrToStructure(IntPtr.Add(pInfo, i * size), typeof(WTS_SESSION_INFO));
                string station = Marshal.PtrToStringAnsi(si.pWinStationName);
                string user = "";
                IntPtr pUser = IntPtr.Zero;
                int bytes = 0;
                if (WTSQuerySessionInformation(IntPtr.Zero, si.SessionID, 5, out pUser, out bytes) && pUser != IntPtr.Zero) {
                    user = Marshal.PtrToStringAnsi(pUser);
                    WTSFreeMemory(pUser);
                }
                list.Add(new WtsSessionInfo {
                    SessionId = si.SessionID,
                    StationName = station,
                    State = si.State,
                    UserName = user
                });
            }
        } finally {
            WTSFreeMemory(pInfo);
        }
        return list.ToArray();
    }
}
"@

$sessions = [WtsHelper]::GetSessions()
$consoleActive = $sessions | Where-Object { $_.StationName -eq 'Console' -and $_.State -eq 0 -and -not [string]::IsNullOrWhiteSpace($_.UserName) }
if ($consoleActive) { exit 0 }

$disc = $sessions | Where-Object { $_.SessionId -gt 0 -and $_.State -eq 4 -and -not [string]::IsNullOrWhiteSpace($_.UserName) } | Sort-Object SessionId -Descending | Select-Object -First 1
if ($disc) {
    & "$env:WINDIR\System32\tscon.exe" $disc.SessionId /dest:console
}
'@

Set-Content -Path $scriptPath -Value $helperScript -Encoding UTF8 -Force
icacls $dir /inheritance:r /grant 'SYSTEM:(OI)(CI)F' /grant 'Administrators:(OI)(CI)F' | Out-Null

$triggerClass = Get-CimClass -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskSessionStateChangeTrigger'
$trigger = New-CimInstance -CimClass $triggerClass -ClientOnly
$trigger.StateChange = 4
$trigger.Delay = 'PT1S'
$trigger.Enabled = $true

$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""
$principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Automatically transfers disconnected RDP sessions to the Console so GUI apps remain accessible via AnyDesk.' -Force | Out-Null
Write-Host "Opravilo '$taskName' je registrirano."

Write-Host '=== 5/7 Navidezni zaslon 16:9 (1920x1080) ===' -ForegroundColor Cyan
if (-not $SkipVdd) {
    $vddBase = 'C:\ProgramData\usbmmidd_v2'
    $diExe = Get-ChildItem $vddBase -Recurse -Filter 'deviceinstaller64.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $diExe) {
        Write-Host 'Prenasam WHQL-podpisan usbmmidd_v2 navidezni zaslon...'
        New-Item -ItemType Directory -Path $vddBase -Force | Out-Null
        $vddZip = Join-Path $env:TEMP 'usbmmidd_v2.zip'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
        Invoke-WebRequest -Uri 'https://www.amyuni.com/downloads/usbmmidd_v2.zip' -OutFile $vddZip -UseBasicParsing
        Expand-Archive -Path $vddZip -DestinationPath $vddBase -Force
        Remove-Item -LiteralPath $vddZip -Force -ErrorAction SilentlyContinue
        $diExe = Get-ChildItem $vddBase -Recurse -Filter 'deviceinstaller64.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if ($diExe) {
        $vddWorkDir = $diExe.DirectoryName
        $hasVddDev = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'USB Mobile Monitor' }
        if (-not $hasVddDev) {
            Push-Location $vddWorkDir
            & $diExe.FullName install usbmmidd.inf usbmmidd | Out-Null
            Pop-Location
        }
        $monReg = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WUDF\Services\usbmmIdd\Parameters\Monitors'
        Remove-Item $monReg -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path $monReg -Force | Out-Null
        Set-ItemProperty -Path $monReg -Name '(default)' -Value '1920,1080'
        Set-ItemProperty -Path $monReg -Name '0' -Value '1920,1080'
        Set-ItemProperty -Path $monReg -Name '1' -Value '2560,1440'

        $vddCtrl = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'USB Mobile Monitor' }
        if (-not $vddCtrl -or $vddCtrl.CurrentHorizontalResolution -ne 1920 -or $vddCtrl.CurrentVerticalResolution -ne 1080) {
            Push-Location $vddWorkDir
            & $diExe.FullName enableidd 0 | Out-Null
            Start-Sleep -Seconds 1
            & $diExe.FullName enableidd 1 | Out-Null
            Pop-Location
            Start-Sleep -Seconds 2
        }

        $vddAction = New-ScheduledTaskAction -Execute $diExe.FullName -Argument 'enableidd 1' -WorkingDirectory $vddWorkDir
        $vddTrigger = New-ScheduledTaskTrigger -AtStartup
        $vddPrincipal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $vddSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName 'EnableVirtual16x9Display' -Action $vddAction -Trigger $vddTrigger -Principal $vddPrincipal -Settings $vddSettings -Description 'Enables 1920x1080 (16:9) virtual display at boot for headless/VM AnyDesk sessions.' -Force | Out-Null

        $switchScript = Join-Path $vddBase 'set-16x9-only.ps1'
        $switchContent = @'
if ($env:SESSIONNAME -like 'RDP-*') { exit 0 }
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class DispCheck {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
    public static bool NeedsExternalSwitch() {
        bool hvAttached = false;
        bool vddPresent = false;
        var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
        for (uint d = 0; EnumDisplayDevices(null, d, ref dd, 0); d++) {
            if (dd.DeviceString != null && dd.DeviceString.IndexOf("Hyper-V Video", StringComparison.OrdinalIgnoreCase) >= 0 && (dd.StateFlags & 1) != 0) hvAttached = true;
            if (dd.DeviceString != null && dd.DeviceString.IndexOf("USB Mobile Monitor", StringComparison.OrdinalIgnoreCase) >= 0) vddPresent = true;
        }
        return hvAttached && vddPresent;
    }
}
"@
if ([DispCheck]::NeedsExternalSwitch()) {
    Start-Process -FilePath "$env:WINDIR\System32\DisplaySwitch.exe" -ArgumentList '/external' -NoNewWindow
}
'@
        Set-Content -Path $switchScript -Value $switchContent -Encoding UTF8 -Force
        icacls $vddBase /inheritance:r /grant 'SYSTEM:(OI)(CI)F' /grant 'Administrators:(OI)(CI)F' /grant 'Users:(OI)(CI)RX' | Out-Null

        $swAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$switchScript`""
        $swTrigger = New-ScheduledTaskTrigger -AtLogOn
        $swPrincipal = New-ScheduledTaskPrincipal -GroupId 'BUILTIN\Users' -RunLevel Limited
        $swSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName 'SwitchToVirtual16x9OnLogon' -Action $swAction -Trigger $swTrigger -Principal $swPrincipal -Settings $swSettings -Description 'Switches Console display to Show only on 2 (1920x1080 virtual monitor) when Hyper-V 1024x768 is attached.' -Force | Out-Null

        if ($env:SESSIONNAME -notlike 'RDP-*') {
            powershell -NoProfile -ExecutionPolicy Bypass -File $switchScript
        }
        Write-Host 'Navidezni zaslon 1920x1080 (16:9) in opravili za vklop ter preklop sta nastavljena.'
    } else {
        Write-Warning 'deviceinstaller64.exe ni bil najden; navidezni zaslon preskocen.'
    }
} else {
    Write-Host 'Navidezni zaslon 16:9 preskocen (--skip-vdd).'
}

Write-Host '=== 6/7 Geslo za AnyDesk Unattended Access ===' -ForegroundColor Cyan
if (-not $SkipPassword) {
    Write-Host 'Vpisi geslo za AnyDesk Unattended Access (ali pritisni Enter za preskok):'
    $sec = Read-Host -AsSecureString
    if ($sec -and $sec.Length -gt 0) {
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try {
            $plain = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $adExe
            $psi.Arguments = '--set-password'
            $psi.RedirectStandardInput = $true
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $p.StandardInput.WriteLine($plain)
            $p.StandardInput.Close()
            $null = $p.WaitForExit(5000)
            Write-Host 'Geslo za Unattended Access je nastavljeno.'
        } finally {
            $plain = $null
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    } else {
        Write-Host 'Geslo preskoceno (nastavis ga lahko v AnyDesk -> Settings -> Access).'
    }
}

Write-Host '=== 7/7 Samodejna Windows prijava ob restartu (AutoLogon) ===' -ForegroundColor Cyan
if (-not $SkipAutoLogon) {
    Write-Host "Vpisi Windows geslo za uporabnika '$env:USERNAME' za samodejno prijavo ob restartu (ali pritisni Enter za preskok):"
    $winSec = Read-Host -AsSecureString
    if ($winSec -and $winSec.Length -gt 0) {
        $localAutologon = Join-Path ($env:AD_SCRIPT_DIR.TrimEnd('\')) 'Autologon64.exe'
        $autologonExe = $localAutologon
        $downloadedTmp = $false
        if (-not (Test-Path -LiteralPath $autologonExe)) {
            $autologonExe = Join-Path $env:TEMP 'Autologon64.exe'
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
            Invoke-WebRequest -Uri 'https://live.sysinternals.com/Autologon64.exe' -OutFile $autologonExe -UseBasicParsing
            $downloadedTmp = $true
        }
        $wbstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($winSec)
        try {
            $wplain = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($wbstr)
            $escapedPw = '"' + ($wplain -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
            $alProc = Start-Process -FilePath $autologonExe -ArgumentList "/accepteula `"$env:USERNAME`" `"$env:USERDOMAIN`" $escapedPw" -NoNewWindow -PassThru -Wait
            if ($alProc.ExitCode -eq 0) {
                Write-Host "AutoLogon za '$env:USERDOMAIN\$env:USERNAME' je omogocen (geslo sifrirano v Windows LSA)."
            } else {
                Write-Warning "Autologon64.exe je vrnil kodo $($alProc.ExitCode). Preveri v GUI z zagonom Autologon64.exe."
            }
        } finally {
            $wplain = $null
            $escapedPw = $null
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($wbstr)
            if ($downloadedTmp) { Remove-Item -LiteralPath $autologonExe -Force -ErrorAction SilentlyContinue }
        }
    } else {
        Write-Host 'AutoLogon preskocen.'
    }
}

$idOut = ''
$tmpOut = Join-Path $env:TEMP 'anydesk_id_out.txt'
$idProc = Start-Process -FilePath $adExe -ArgumentList '--get-id' -NoNewWindow -RedirectStandardOutput $tmpOut -PassThru
$null = $idProc.WaitForExit(4000)
if (-not $idProc.HasExited) { $idProc.Kill() }
if (Test-Path $tmpOut) {
    $idOut = (Get-Content $tmpOut -Raw).Trim()
    Remove-Item $tmpOut -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host "Racunalnik: $env:COMPUTERNAME" -ForegroundColor Green
Write-Host "AnyDesk ID: $idOut" -ForegroundColor Green
