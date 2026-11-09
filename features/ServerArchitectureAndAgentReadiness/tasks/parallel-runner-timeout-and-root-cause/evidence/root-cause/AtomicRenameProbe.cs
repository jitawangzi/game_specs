using System;
using System.IO;
using System.ComponentModel;
using System.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class AtomicRenameProbe {
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern SafeFileHandle CreateFileW(string n,uint a,uint s,IntPtr sec,uint d,uint f,IntPtr t);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool SetFileInformationByHandle(SafeFileHandle h,int c,IntPtr b,uint size);
 public static void Move(string source,string target) {
  using var handle=CreateFileW(source,0x10000,7,IntPtr.Zero,3,0,IntPtr.Zero);
  if(handle.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error());
  byte[] name=Encoding.Unicode.GetBytes(Path.GetFullPath(target));int offset=IntPtr.Size==8?20:12;int size=offset+name.Length;IntPtr buffer=Marshal.AllocHGlobal(size);
  try{for(int i=0;i<size;i++)Marshal.WriteByte(buffer,i,0);Marshal.WriteInt32(buffer,0,3);Marshal.WriteInt32(buffer,offset-4,name.Length);Marshal.Copy(name,0,IntPtr.Add(buffer,offset),name.Length);if(!SetFileInformationByHandle(handle,22,buffer,(uint)size))throw new Win32Exception(Marshal.GetLastWin32Error());}finally{Marshal.FreeHGlobal(buffer);}
 }
}
