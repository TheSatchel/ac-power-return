$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
Add-Type @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class TrialEfi {
    [StructLayout(LayoutKind.Sequential)]
    struct Luid { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)]
    struct Privilege { public int Count; public Luid Luid; public int Flags; }
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("advapi32.dll",SetLastError=true)] static extern bool OpenProcessToken(IntPtr p,uint access,out IntPtr t);
    [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool LookupPrivilegeValue(string pc,string name,out Luid luid);
    [DllImport("advapi32.dll",SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr token,bool disable,ref Privilege p,int length,IntPtr previous,IntPtr size);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern int GetFirmwareEnvironmentVariableEx(string name,string guid,byte[] data,int size,out uint attrs);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool SetFirmwareEnvironmentVariableEx(string name,string guid,byte[] data,int size,uint attrs);
    public static void Enable() {
        IntPtr token;
        if(!OpenProcessToken(GetCurrentProcess(),0x28,out token)) throw new Win32Exception();
        try {
            Luid luid;
            if(!LookupPrivilegeValue(null,"SeSystemEnvironmentPrivilege",out luid)) throw new Win32Exception();
            var p=new Privilege { Count=1,Luid=luid,Flags=2 };
            if(!AdjustTokenPrivileges(token,false,ref p,0,IntPtr.Zero,IntPtr.Zero) || Marshal.GetLastWin32Error()!=0)
                throw new Win32Exception();
        } finally { CloseHandle(token); }
    }
    public static byte[] Read(string name,string guid) {
        Enable();
        byte[] b=new byte[16384];
        uint attrs;
        int length=GetFirmwareEnvironmentVariableEx(name,guid,b,b.Length,out attrs);
        if(length==0) {
            int error=Marshal.GetLastWin32Error();
            if(error==203) return null;
            throw new Win32Exception(error,name);
        }
        Array.Resize(ref b,length);
        return b;
    }
    public static void Write(string name,string guid,byte[] data) {
        Enable();
        if(!SetFirmwareEnvironmentVariableEx(name,guid,data,data==null?0:data.Length,data==null?0u:7u))
            throw new Win32Exception(Marshal.GetLastWin32Error(),name);
    }
    public static bool Equal(byte[] lhs,byte[] rhs) {
        if(lhs==null || rhs==null || lhs.Length!=rhs.Length) return false;
        for(int i=0;i<lhs.Length;i++) if(lhs[i]!=rhs[i]) return false;
        return true;
    }
    public static uint MinuteKey(DateTime time) {
        return (uint)(((((time.Year-2000)*12+time.Month)*32+time.Day)*24+time.Hour)*60+time.Minute);
    }
}
'@
[TrialEfi]::Enable()
$GlobalEfi='{8be4df61-93ca-11d2-aa0d-00e098032b8c}'
$TrialGuid='{d03e36fd-9b09-41a8-8e34-d90aa17cdbf2}'

$InstallRoot = Join-Path $env:ProgramData 'AcPowerReturn'
$ConfigPath = Join-Path $InstallRoot 'install.json'
$TaskName = 'AC Power Return Battery Shutdown'
$EfiRelativePath = '\EFI\AcPowerReturn\omen_ac_wake.efi'

function Assert-Compatible {
    $board = Get-CimInstance Win32_BaseBoard
    $bios = Get-CimInstance Win32_BIOS
    if ($board.Manufacturer -notmatch '^HP\b' -or $board.Product -ne '8A1A' -or $bios.SMBIOSBIOSVersion -ne 'F.19') {
        throw "Unsupported hardware profile: $($board.Manufacturer) $($board.Product), BIOS $($bios.SMBIOSBIOSVersion)."
    }
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'Use 64-bit Windows PowerShell on x64 Windows.' }
    if (Confirm-SecureBootUEFI) { throw 'The current Secure Boot policy does not permit this unsigned test-profile UEFI application.' }
    $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive
    if ($null -eq $volume -or $volume.ProtectionStatus -ne 'Off' -or $volume.VolumeStatus -ne 'FullyDecrypted') {
        throw 'This profile requires a fully decrypted Windows system volume.'
    }
}

function Use-SystemEsp([scriptblock]$action) {
    $drive = @('Z:','Y:','X:','W:','V:') | Where-Object { !(Test-Path "$_\") } | Select-Object -First 1
    if (!$drive) { throw 'No unused drive letter is available for the EFI System Partition.' }
    & mountvol.exe $drive /S | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not mount the EFI System Partition.' }
    try { & $action $drive }
    finally { & mountvol.exe $drive /D | Out-Null }
}

function Get-OwnedBootOption($config) {
    if ([string]$config.BootEntry -notmatch '^Boot[0-9A-F]{4}$') { throw 'Invalid boot slot in installation manifest.' }
    $actual = [TrialEfi]::Read($config.BootEntry, $GlobalEfi)
    $expected = [Convert]::FromBase64String($config.BootOption)
    if (![TrialEfi]::Equal($actual, $expected)) { throw 'The UEFI entry is missing or differs from the installation manifest.' }
    return [Convert]::ToUInt16($config.BootEntry.Substring(4), 16)
}
