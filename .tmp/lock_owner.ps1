Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class RestartManager {
  [StructLayout(LayoutKind.Sequential)] public struct RM_UNIQUE_PROCESS { public int dwProcessId; public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct RM_PROCESS_INFO { public RM_UNIQUE_PROCESS Process; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string strAppName; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=64)] public string strServiceShortName; public uint ApplicationType; public uint AppStatus; public uint TSSessionId; [MarshalAs(UnmanagedType.Bool)] public bool bRestartable; }
  [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] public static extern int RmStartSession(out uint session, int flags, StringBuilder key);
  [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] public static extern int RmRegisterResources(uint session, uint fileCount, string[] files, uint appCount, RM_UNIQUE_PROCESS[] apps, uint serviceCount, string[] services);
  [DllImport("rstrtmgr.dll")] public static extern int RmGetList(uint session, out uint needed, ref uint count, [In, Out] RM_PROCESS_INFO[] info, ref uint reasons);
  [DllImport("rstrtmgr.dll")] public static extern int RmEndSession(uint session);
}
'@
$session = [uint32]0
$key = [System.Text.StringBuilder]::new(33)
[void][RestartManager]::RmStartSession([ref]$session, 0, $key)
[void][RestartManager]::RmRegisterResources($session, 1, @('C:\FLUTTER\flutter\bin\cache\lockfile'), 0, $null, 0, $null)
$needed = [uint32]0; $count = [uint32]0; $reasons = [uint32]0
$result = [RestartManager]::RmGetList($session, [ref]$needed, [ref]$count, $null, [ref]$reasons)
if ($needed -gt 0) {
  $count = $needed
  $items = [RestartManager+RM_PROCESS_INFO[]]::new($count)
  $result = [RestartManager]::RmGetList($session, [ref]$needed, [ref]$count, $items, [ref]$reasons)
  $items | ForEach-Object { Get-Process -Id $_.Process.dwProcessId -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime }
} else { "RmGetList result=$result; no owner reported" }
[void][RestartManager]::RmEndSession($session)
