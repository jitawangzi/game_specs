using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Diagnostics;
public class LockRaceProbe {
 public static object Run(string path,bool unlink,int seconds) {
 long success=0,sharing=0,denied=0,removeFail=0; string sample=null;
 var watch=Stopwatch.StartNew();
 Parallel.For(0,8,i=>{while(watch.Elapsed.TotalSeconds<seconds){FileStream s=null;try{s=File.Open(path,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None);}catch(IOException){Interlocked.Increment(ref sharing);continue;}catch(Exception e){Interlocked.Increment(ref denied);Interlocked.CompareExchange(ref sample,e.GetType().FullName+" 0x"+e.HResult.ToString("X8")+" "+e.Message,null);continue;}
 s.Dispose();Interlocked.Increment(ref success);if(unlink){try{File.Delete(path);}catch{Interlocked.Increment(ref removeFail);}}
 }});return new {unlink,success,sharing,denied,removeFail,sample,elapsed=watch.Elapsed.TotalSeconds};
 }
}
