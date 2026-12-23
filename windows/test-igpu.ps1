# Checks the Intel iGPU inside the VM and draws 500 full HD images with it.
# Changes nothing. Usage: powershell -ExecutionPolicy Bypass -File test-igpu.ps1
Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name)  driver $($_.DriverVersion)  code $($_.ConfigManagerErrorCode)" }
$vbs = (Get-CimInstance -Namespace root/Microsoft/Windows/DeviceGuard Win32_DeviceGuard).VirtualizationBasedSecurityStatus
"Virtualization-based security: $vbs (must be 0)"
Add-Type -TypeDefinition @'
using System;using System.Text;using System.Diagnostics;using System.Runtime.InteropServices;
public static class G{
[DllImport("dxgi.dll")]static extern int CreateDXGIFactory1(ref Guid r,out IntPtr f);
[DllImport("d3d11.dll")]static extern int D3D11CreateDevice(IntPtr a,int t,IntPtr s,uint fl,IntPtr l,uint n,uint v,out IntPtr d,out int fo,out IntPtr c);
static T F<T>(IntPtr o,int i){return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(o),i*IntPtr.Size),typeof(T));}
delegate int Enum(IntPtr o,uint i,out IntPtr a);delegate int Desc(IntPtr o,IntPtr d);
delegate int Tex(IntPtr o,uint[] d,IntPtr i,out IntPtr t);delegate int Rtv(IntPtr o,IntPtr r,IntPtr d,out IntPtr v);
delegate void Clr(IntPtr o,IntPtr v,float[] c);delegate void Cpy(IntPtr o,IntPtr d,IntPtr s);delegate int MapD(IntPtr o,IntPtr r,uint s,int t,uint f,byte[] m);delegate void Un(IntPtr o,IntPtr r,uint s);delegate int Rem(IntPtr o);
public static string Run(){var sb=new StringBuilder();Guid g=new Guid("770aae78-f26f-4dba-a829-253c83d1b387");IntPtr f;CreateDXGIFactory1(ref g,out f);
for(uint i=0;;i++){IntPtr a;if(F<Enum>(f,12)(f,i,out a)!=0)break;IntPtr d=Marshal.AllocHGlobal(400);F<Desc>(a,10)(a,d);string n=Marshal.PtrToStringUni(d);uint ven=(uint)Marshal.ReadInt32(d,256);long sh=Marshal.ReadInt64(d,288);sb.AppendLine(n+" vendor "+ven.ToString("X")+" shared memory "+(sh>>20)+" MB");
if(ven!=0x8086)continue;IntPtr dev,c;int fl;int h=D3D11CreateDevice(a,0,IntPtr.Zero,0,IntPtr.Zero,0,7,out dev,out fl,out c);sb.AppendLine("D3D11 "+h.ToString("X")+" level "+fl.ToString("X"));if(h!=0)continue;
uint[] t={1920,1080,1,1,28,1,0,0,0x20,0,0};uint[] st={1920,1080,1,1,28,1,0,3,0,0x20000,0};IntPtr T,X,V;int e1=F<Tex>(dev,5)(dev,t,IntPtr.Zero,out T),e2=F<Tex>(dev,5)(dev,st,IntPtr.Zero,out X),e3=F<Rtv>(dev,9)(dev,T,IntPtr.Zero,out V);
int ok=0;var w=Stopwatch.StartNew();int N=500;for(int k=0;k<N;k++){byte q=(byte)(k%256);F<Clr>(c,50)(c,V,new float[]{q/255f,0,1,1});F<Cpy>(c,47)(c,X,T);byte[] m=new byte[16];if(F<MapD>(c,14)(c,X,0,1,0,m)!=0)break;IntPtr p=(IntPtr)BitConverter.ToInt64(m,0);if(Marshal.ReadByte(p)==q&&Marshal.ReadByte(p,2)==255)ok++;F<Un>(c,15)(c,X,0);}
sb.AppendLine("1080p rendering: "+ok+"/"+N+" exact images, "+(w.ElapsedMilliseconds/(double)N).ToString("0.0")+" ms/image, device state "+F<Rem>(dev,38)(dev).ToString("X"));}return sb.ToString();}}
'@
[G]::Run()
