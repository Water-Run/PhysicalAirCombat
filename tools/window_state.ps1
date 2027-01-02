# SPDX-License-Identifier: GPL-3.0-or-later
# Starts a packaged build the way a player does, on a desktop of its own that
# nobody sees, and looks at the window from outside: frame, size, region, and
# whether Windows itself draws the title bar. The checks with --qa open an
# ordinary window at once and never come this way.
#   powershell -ExecutionPolicy Bypass -File window_state.ps1 -Exe <path> [-Log <file>]
# It needs a signed-in session. Over ssh, start it as an interactive task.
# Exit code 0: every state was right.
param([Parameter(Mandatory=$true)][string]$Exe,[string]$Log='',[int]$Seconds=150)
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;using System.Runtime.InteropServices;
public static class PacWindow{
 public delegate bool Each(IntPtr h,IntPtr l);
 [StructLayout(LayoutKind.Sequential)] public struct Box{public int l,t,r,b;public override string ToString(){return l+","+t+" "+r+","+b;}}
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct Start{public int cb;public string r,desk,title;public int x,y,w,h,cx,cy,fa,flags;public short sw,r2;public IntPtr r3,i,o,e;}
 [StructLayout(LayoutKind.Sequential)] struct Made{public IntPtr p,t;public int pid,tid;}
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)] public static extern IntPtr CreateDesktop(string n,IntPtr a,IntPtr b,int f,uint r,IntPtr s);
 [DllImport("user32.dll")] public static extern bool EnumDesktopWindows(IntPtr d,Each p,IntPtr l);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll",EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetLong(IntPtr h,int i);
 [DllImport("user32.dll")] public static extern int GetWindowRgnBox(IntPtr h,out Box r);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out Box r);
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h,out Box r);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int a,out int v,int n);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcess(string a,string c,IntPtr x,IntPtr y,bool i,uint f,IntPtr e,string d,ref Start s,out Made p);
 // Below normal priority, so that it never takes time from the person at the machine.
 public static int Run(string command,string folder,string desk){var s=new Start();s.cb=Marshal.SizeOf(s);s.desk=desk;Made p;return CreateProcess(null,command,IntPtr.Zero,IntPtr.Zero,false,0x4000,IntPtr.Zero,folder,ref s,out p)?p.pid:-Marshal.GetLastWin32Error();}
}
"@
$script:failed=0
function Say($text){ $text; if($Log){ $text | Out-File $Log -Append -Encoding utf8 } }
if($Log){ Remove-Item $Log -ErrorAction SilentlyContinue }
$desk=[PacWindow]::CreateDesktop('pac-window-state',[IntPtr]::Zero,[IntPtr]::Zero,0,0x10000000,[IntPtr]::Zero)
if($desk -eq [IntPtr]::Zero){ Say 'FAIL  no desktop for the check'; exit 2 }
$id=[PacWindow]::Run("`"$Exe`"",(Split-Path $Exe),'winsta0\pac-window-state')
if($id -lt 0){ Say "FAIL  cannot start, error $(-$id)"; exit 2 }
$game=Get-Process -Id $id
function Look{
  $script:seen=$null
  [void][PacWindow]::EnumDesktopWindows($desk,{param($h,$x)
    $p=0;[void][PacWindow]::GetWindowThreadProcessId($h,[ref]$p)
    $ex=[int64][PacWindow]::GetLong($h,-20)
    if([int]$p -eq $id -and [PacWindow]::IsWindowVisible($h) -and ($ex -band 0x40000)){
      $r=New-Object PacWindow+Box;$q=New-Object PacWindow+Box;$n=0
      [void][PacWindow]::GetWindowRect($h,[ref]$r);$k=[PacWindow]::GetWindowRgnBox($h,[ref]$q)
      [void][PacWindow]::DwmGetWindowAttribute($h,1,[ref]$n,4)
      $style=[int64][PacWindow]::GetLong($h,-16)
      $script:seen=[pscustomobject]@{Handle=$h;Framed=($style -band 0xC00000) -eq 0xC00000;Maximised=($style -band 0x1000000) -ne 0;Region=$k;Drawn=$n;Place="$r";Style='{0:x}' -f $style}
    }; $true },[IntPtr]::Zero)
  $script:seen
}
function Until($test,$what,$limit){
  $clock=[Diagnostics.Stopwatch]::StartNew();$last=''
  while(-not $game.HasExited -and $clock.Elapsed.TotalSeconds -lt $limit){
    $w=Look
    if($w){
      $line="      style $($w.Style) at $($w.Place) region $($w.Region) drawn $($w.Drawn)"
      if($line -ne $last){ Say $line; $last=$line }
      if(& $test $w){ return $w }
    }
    Start-Sleep -Milliseconds 150
  }
  $script:failed++; Say "FAIL  $what"; return $null
}
function Good($w,$what,$whole){
  $ok=$w -and $w.Framed -and $w.Drawn -eq 1 -and $w.Region -eq 0 -and $w.Maximised -eq $whole
  if(-not $ok){ $script:failed++ }
  Say "$(if($ok){'ok   '}else{'FAIL '}) $what"
}
try{
  $w=Until {param($w) $w.Framed} 'the launcher opens' $Seconds
  Start-Sleep 3; Good (Look) 'launcher: frame drawn by the system, a window of its own' $false
  # The way in is the button in the lower right corner.
  $c=New-Object PacWindow+Box;[void][PacWindow]::GetClientRect($w.Handle,[ref]$c)
  $at=[IntPtr]([int](($c.r*.86)) -bor ([int]($c.b*.975) -shl 16))
  [void][PacWindow]::PostMessage($w.Handle,0x200,[IntPtr]0,$at);Start-Sleep -Milliseconds 300
  [void][PacWindow]::PostMessage($w.Handle,0x201,[IntPtr]1,$at);Start-Sleep -Milliseconds 120
  [void][PacWindow]::PostMessage($w.Handle,0x202,[IntPtr]0,$at)
  $w=Until {param($w) -not $w.Framed} 'the way into the simulator' 30
  if($w){
    $w=Until {param($w) $w.Framed} 'the menu opens' $Seconds
    Start-Sleep 3; Good (Look) 'menu: frame drawn by the system, really maximised' $true
    [void][PacWindow]::PostMessage($w.Handle,0x112,[IntPtr]0xF120,[IntPtr]0)
    Start-Sleep 2; Good (Look) 'restored: frame drawn by the system' $false
    [void][PacWindow]::PostMessage($w.Handle,0x112,[IntPtr]0xF030,[IntPtr]0)
    Start-Sleep 2; Good (Look) 'maximised again by its button' $true
    foreach($i in 1,2){
      [void][PacWindow]::PostMessage($w.Handle,0x100,[IntPtr]0x7A,[IntPtr]0x00570001);Start-Sleep -Milliseconds 80
      [void][PacWindow]::PostMessage($w.Handle,0x101,[IntPtr]0x7A,[IntPtr]([int64]0xC0570001))
      if($i -eq 1){ [void](Until {param($w) -not $w.Framed} 'full screen with F11' 10) }
      Start-Sleep 2
    }
    Good (Look) 'back from full screen: maximised as before' $true
  }
}finally{
  if(-not $game.HasExited){ $game.Kill() }
}
Say "failures $script:failed"
exit [int]($script:failed -gt 0)
