# Load a .prg into the running Connect IQ simulator and save a picture of the simulator window.
#   pwsh tools/simshot.ps1 bin/apppreview.prg out.png [-Device instinct2x] [-Wait 6]
param(
    [Parameter(Mandatory)] [string] $Prg,
    [Parameter(Mandatory)] [string] $Out,
    [string] $Device = 'instinct2x',
    [int] $Wait = 6
)
$ErrorActionPreference = 'Stop'
$sdk = (Get-Content "$env:APPDATA\Garmin\ConnectIQ\current-sdk.cfg").Trim()
if (-not (Get-Process simulator -ErrorAction SilentlyContinue)) {
    Start-Process "$sdk\bin\simulator.exe"
    Start-Sleep 10
}
$prgPath = (Resolve-Path $Prg).Path
$job = Start-Job { param($s, $p, $d) & "$s\bin\monkeydo.bat" $p $d 2>&1 } -ArgumentList $sdk, $prgPath, $Device
Wait-Job $job -Timeout 30 | Out-Null
Receive-Job $job
Start-Sleep $Wait

Add-Type -AssemblyName System.Drawing
if (-not ('SimShot' -as [type])) {
    Add-Type @"
using System; using System.Runtime.InteropServices;
public class SimShot {
  [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Ri, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@
}
[SimShot]::SetProcessDPIAware() | Out-Null
$h = (Get-Process simulator | Select-Object -First 1).MainWindowHandle
$r = New-Object SimShot+R
[SimShot]::GetWindowRect($h, [ref]$r) | Out-Null
$bmp = New-Object System.Drawing.Bitmap ($r.Ri - $r.L), ($r.B - $r.T)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$dc = $g.GetHdc()
[SimShot]::PrintWindow($h, $dc, 2) | Out-Null
$g.ReleaseHdc($dc)
$bmp.Save($Out)
"saved $Out"
