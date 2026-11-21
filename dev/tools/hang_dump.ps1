# Usage (32-bit PowerShell, srcds is 32-bit): C:/Windows/SysWOW64/WindowsPowerShell/v1.0/powershell.exe -File dev/tools/hang_dump.ps1 -ProcId <srcds pid> -Out <file.dmp>  (dev/docs/HANG.md)
param([int]$ProcId, [string]$Out)
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class MD {
  [DllImport("dbghelp.dll", SetLastError=true)]
  public static extern bool MiniDumpWriteDump(IntPtr hProcess, uint pid, IntPtr hFile, uint type, IntPtr e, IntPtr u, IntPtr c);
}
"@
$p = Get-Process -Id $ProcId
$fs = [System.IO.File]::Create($Out)
$ok = [MD]::MiniDumpWriteDump($p.Handle, [uint32]$ProcId, $fs.SafeFileHandle.DangerousGetHandle(), 0, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
$fs.Close()
"dump ok=$ok $Out $((Get-Item $Out).Length)"
