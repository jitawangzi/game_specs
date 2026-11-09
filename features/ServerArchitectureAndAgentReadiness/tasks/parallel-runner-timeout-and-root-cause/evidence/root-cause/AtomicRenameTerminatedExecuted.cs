using System.Threading;using System.Threading.Tasks;using System.Collections.Concurrent;using System;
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
  if(handle.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error(),"Native:"+Marshal.GetLastWin32Error());
  byte[] name=Encoding.Unicode.GetBytes(Path.GetFullPath(target));int offset=IntPtr.Size==8?20:12;int size=Math.Max(24,offset+name.Length+2);IntPtr buffer=Marshal.AllocHGlobal(size);
  try{for(int i=0;i<size;i++)Marshal.WriteByte(buffer,i,0);Marshal.WriteInt32(buffer,0,3);Marshal.WriteInt32(buffer,offset-4,name.Length);Marshal.Copy(name,0,IntPtr.Add(buffer,offset),name.Length);if(!SetFileInformationByHandle(handle,22,buffer,(uint)size))throw new Win32Exception(Marshal.GetLastWin32Error(),"Native:"+Marshal.GetLastWin32Error());}finally{Marshal.FreeHGlobal(buffer);}
 }
}





public static class PosixPublishRaceProbe {
 public static object Run(string directory, bool replace) {
  Directory.CreateDirectory(directory); string path=Path.Combine(directory,"state.json");File.WriteAllText(path,"old");
  long missing=0,opens=0,writes=0; var errors=new ConcurrentDictionary<string,int>();int done=0;
  Action<string,Exception> log=(kind,e)=>errors.AddOrUpdate(kind+":"+e.GetType().Name+":"+e.HResult.ToString("X8")+":"+e.Message,1,(_,v)=>v+1);
  var readers=new Task[4];for(int i=0;i<4;i++)readers[i]=Task.Run(()=>{while(Volatile.Read(ref done)==0){if(!File.Exists(path))Interlocked.Increment(ref missing);try{using var s=File.Open(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);using var r=new StreamReader(s);r.ReadToEnd();Interlocked.Increment(ref opens);}catch(Exception e){log("read",e);}}});
  try {for(int i=0;i<5000;i++){string temp=path+"."+i+".tmp",backup=temp+".backup";File.WriteAllText(temp,"value-"+i);try{if(replace)File.Replace(temp,path,backup);else AtomicRenameProbe.Move(temp,path);Interlocked.Increment(ref writes);}catch(Exception e){log("write",e);}finally{if(File.Exists(path)){if(File.Exists(temp))File.Delete(temp);if(File.Exists(backup))File.Delete(backup);}}}}
  finally{Volatile.Write(ref done,1);Task.WaitAll(readers);}
  return new{replace,missing,opens,writes,errors};
 }
}
