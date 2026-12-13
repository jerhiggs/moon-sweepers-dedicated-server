// Hosted-runner fixture only: launch the EXACT EXE with a restricted current-user token.
// No changes to the release executable, no production test switches, no account password.
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using System.Security.Principal;
public static class SetupLimitedToken {
 [StructLayout(LayoutKind.Sequential)] struct SID_AND_ATTRIBUTES { public IntPtr Sid; public uint Attributes; }
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct STARTUPINFO {
  public int cb; public string reserved; public string desktop; public string title;
  public int x,y,xSize,ySize,xChars,yChars; public uint fill,flags; public short show,reserved2;
  public IntPtr reservedPtr,input,output,error;
 }
 [StructLayout(LayoutKind.Sequential)] struct PROCESS_INFORMATION { public IntPtr process,thread;public uint pid,tid; }
 [StructLayout(LayoutKind.Sequential)] struct TOKEN_DEFAULT_DACL { public IntPtr DefaultDacl; }
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(string s,uint revision,out IntPtr descriptor,out uint size);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool GetSecurityDescriptorDacl(IntPtr descriptor,out bool present,out IntPtr acl,out bool defaulted);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool SetTokenInformation(IntPtr token,int kind,ref TOKEN_DEFAULT_DACL info,int size);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool GetTokenInformation(IntPtr token,int kind,IntPtr info,int size,out int required);
 [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr h);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool OpenProcessToken(IntPtr p,uint access,out IntPtr token);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool ConvertStringSidToSid(string s,out IntPtr sid);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool CreateRestrictedToken(IntPtr existing,uint flags,uint disableCount,SID_AND_ATTRIBUTES[] disable,uint deleteCount,IntPtr delete,uint restrictCount,IntPtr restrict,out IntPtr token);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcessAsUser(IntPtr token,string app,StringBuilder command,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr environment,string cwd,ref STARTUPINFO start,out PROCESS_INFORMATION result);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcessWithTokenW(IntPtr token,uint logon,string app,StringBuilder command,uint flags,IntPtr environment,string cwd,ref STARTUPINFO start,out PROCESS_INFORMATION result);
 public static int Start(string exe) { return Start(exe, ""); }
 public static int Start(string exe, string arguments) {
  IntPtr original=IntPtr.Zero,limited=IntPtr.Zero,admin=IntPtr.Zero;
  try {
   if(!OpenProcessToken(GetCurrentProcess(),0xF01FF,out original))throw new Win32Exception();
   if(!ConvertStringSidToSid("S-1-5-32-544",out admin))throw new Win32Exception();
   var disable=new[]{new SID_AND_ATTRIBUTES{Sid=admin,Attributes=0}};
   if(!CreateRestrictedToken(original,1,1,disable,0,IntPtr.Zero,0,IntPtr.Zero,out limited))throw new Win32Exception();
   int needed;GetTokenInformation(limited,6,IntPtr.Zero,0,out needed);
   IntPtr info=Marshal.AllocHGlobal(needed);
   try {
    if(!GetTokenInformation(limited,6,info,needed,out needed))throw new Win32Exception();
    IntPtr oldAcl=Marshal.ReadIntPtr(info);int size=(ushort)Marshal.ReadInt16(oldAcl,2);
    byte[] bytes=new byte[size];Marshal.Copy(oldAcl,bytes,0,size);
    var acl=new System.Security.AccessControl.RawAcl(bytes,0);
    bool userAce=false,adminAce=false;
    foreach(System.Security.AccessControl.GenericAce ace in acl){var known=ace as System.Security.AccessControl.KnownAce;if(known!=null){userAce|=known.SecurityIdentifier.Equals(WindowsIdentity.GetCurrent().User);adminAce|=known.SecurityIdentifier.Value=="S-1-5-32-544";}}
    Console.WriteLine("Restricted fixture inherited default DACL: userAce="+userAce+", adminAce="+adminAce);
   }finally{Marshal.FreeHGlobal(info);}
   // DISABLE_MAX_PRIVILEGE + deny-only Administrators must not leave an admin-only
   // default object DACL. Newly created child process/thread objects need their
   // actual user SID, just as normal non-admin logon tokens do. No privileges added.
   IntPtr sd=IntPtr.Zero;uint sdSize;
   try {
    string sid=WindowsIdentity.GetCurrent().User.Value;
    if(!ConvertStringSecurityDescriptorToSecurityDescriptor("D:(A;;GA;;;SY)(A;;GA;;;"+sid+")",1,out sd,out sdSize))throw new Win32Exception();
    bool present,defaulted;IntPtr acl;
    if(!GetSecurityDescriptorDacl(sd,out present,out acl,out defaulted)||!present)throw new Win32Exception();
    var dacl=new TOKEN_DEFAULT_DACL{DefaultDacl=acl};
    if(!SetTokenInformation(limited,6,ref dacl,Marshal.SizeOf(dacl)))throw new Win32Exception();
   }finally{if(sd!=IntPtr.Zero)LocalFree(sd);}
   var start=new STARTUPINFO();start.cb=Marshal.SizeOf(start);start.desktop="winsta0\\default";
   PROCESS_INFORMATION p;
   if(!CreateProcessAsUser(limited,exe,new StringBuilder("\""+exe+"\" "+arguments),IntPtr.Zero,IntPtr.Zero,false,0,IntPtr.Zero,null,ref start,out p)) {
    Console.WriteLine("Fixture CreateProcessAsUser failure: "+Marshal.GetLastWin32Error());
    if(!CreateProcessWithTokenW(limited,0,exe,new StringBuilder("\""+exe+"\" "+arguments),0,IntPtr.Zero,null,ref start,out p))throw new Win32Exception();
   }
   CloseHandle(p.thread);CloseHandle(p.process);return (int)p.pid;
  } finally {if(admin!=IntPtr.Zero)LocalFree(admin);if(limited!=IntPtr.Zero)CloseHandle(limited);if(original!=IntPtr.Zero)CloseHandle(original);}
 }
}
