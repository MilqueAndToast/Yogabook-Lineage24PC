# Give the tablet Google's signed "Android Bootloader Interface" driver when Windows does not pick one itself.
# Run as administrator, with the tablet connected and in fastboot or DnX mode.
# First install Google's USB driver: https://developer.android.com/studio/run/win-usb
#   pnputil /add-driver android_winusb.inf /install
$ErrorActionPreference = 'Stop'; $desc = 'Android Bootloader Interface'
$inf = Get-ChildItem "$env:windir\INF\oem*.inf" | Where-Object { Select-String -Path $_ -Pattern $desc -Quiet } | Select-Object -Last 1
if (-not $inf) { throw "Google's USB driver is not installed yet (see the top of this file)" }
"driver file: $($inf.FullName)"
# 8087:09EF is the tablet in normal fastboot, 8087:0A65 is DnX mode
$dev = @(Get-PnpDevice -PresentOnly -ErrorAction Ignore | Where-Object { $_.InstanceId -match '^USB\\VID_8087&PID_(09EF|0A65)\\' })
if (-not $dev) { throw 'the tablet is not connected in fastboot or DnX mode' }
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')) { throw 'run this as administrator' }
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.ComponentModel;
public static class Drv {
  [StructLayout(LayoutKind.Sequential)] struct DevInfo { public int cb; public Guid cls; public uint inst; public IntPtr res; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct Params { public int cb; public uint Flags; public uint FlagsEx; public IntPtr hwnd; public IntPtr h; public IntPtr ctx; public IntPtr q; public UIntPtr cir; public uint r; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=260)] public string path; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct DrvInfo { public int cb; public uint type; public UIntPtr res; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string desc; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string mfg; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string prov; public long date; public ulong ver; }
  const string S="setupapi.dll";
  [DllImport(S,SetLastError=true)] static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr g, IntPtr h);
  [DllImport(S,SetLastError=true,CharSet=CharSet.Unicode)] static extern bool SetupDiOpenDeviceInfoW(IntPtr s,string id,IntPtr h,uint f,ref DevInfo d);
  [DllImport(S,SetLastError=true,CharSet=CharSet.Unicode)] static extern bool SetupDiGetDeviceInstallParamsW(IntPtr s,ref DevInfo d,ref Params p);
  [DllImport(S,SetLastError=true,CharSet=CharSet.Unicode)] static extern bool SetupDiSetDeviceInstallParamsW(IntPtr s,ref DevInfo d,ref Params p);
  [DllImport(S,SetLastError=true,CharSet=CharSet.Unicode)] static extern bool SetupDiSetDeviceRegistryPropertyW(IntPtr s,ref DevInfo d,uint prop,string buf,int size);
  [DllImport(S,SetLastError=true)] static extern bool SetupDiBuildDriverInfoList(IntPtr s,ref DevInfo d,uint t);
  [DllImport(S,SetLastError=true,CharSet=CharSet.Unicode)] static extern bool SetupDiEnumDriverInfoW(IntPtr s,ref DevInfo d,uint t,uint i,ref DrvInfo r);
  [DllImport("newdev.dll",SetLastError=true)] static extern bool DiInstallDevice(IntPtr w,IntPtr s,ref DevInfo d,ref DrvInfo r,uint f,out bool reboot);
  static void Ck(bool ok,string w){ if(!ok) throw new Win32Exception(Marshal.GetLastWin32Error(), w+": "+new Win32Exception(Marshal.GetLastWin32Error()).Message); }
  public static string Go(string id,string inf,string desc){
    IntPtr s=SetupDiCreateDeviceInfoList(IntPtr.Zero,IntPtr.Zero); var d=new DevInfo(); d.cb=Marshal.SizeOf(d);
    Ck(SetupDiOpenDeviceInfoW(s,id,IntPtr.Zero,0,ref d),"open");
    string g="{3f966bd9-fa04-4ec5-991c-d326973b5128}"; Ck(SetupDiSetDeviceRegistryPropertyW(s,ref d,8,g,(g.Length+1)*2),"class");
    Ck(SetupDiOpenDeviceInfoW(s,id,IntPtr.Zero,0,ref d),"reopen");
    var p=new Params(); p.cb=Marshal.SizeOf(p); Ck(SetupDiGetDeviceInstallParamsW(s,ref d,ref p),"get params");
    p.Flags|=0x00010000; p.FlagsEx|=0x00000800; p.path=inf; Ck(SetupDiSetDeviceInstallParamsW(s,ref d,ref p),"set params");
    Ck(SetupDiBuildDriverInfoList(s,ref d,1),"list");
    var r=new DrvInfo(); r.cb=Marshal.SizeOf(r); string seen="";
    for(uint i=0; SetupDiEnumDriverInfoW(s,ref d,1,i,ref r); i++){ seen+=r.desc+"; "; if(r.desc==desc){ bool rb; Ck(DiInstallDevice(IntPtr.Zero,s,ref d,ref r,0,out rb),"install"); return "installed: "+r.desc+" ("+r.prov+"), restart needed: "+rb; } }
    return "driver not listed; saw: "+seen; } }
'@

foreach ($d in $dev) {
    if ($d.Status -eq 'OK') { "already has a driver: $($d.FriendlyName)"; continue }
    try { [Drv]::Go($d.InstanceId, $inf.FullName, $desc) } catch { "failed: $($_.Exception.InnerException.Message)"; exit 1 }
}
