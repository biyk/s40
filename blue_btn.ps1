# blue_btn.ps1 (ASCII only) - the accent-button scanner (blue AND green), shared by SteamOnceUI.ps1
# (live screen) and test_btn.ps1 (offline regression on saved PNGs), so the test really covers the
# code the cycle runs.
#
# WHY C#: the scan touches every pixel of a ~620x420 rect. In PowerShell (even reading a LockBits
# buffer through a function) one scan of a rect WITHOUT a button took 215 SECONDS, which froze the
# "wait 45 s" loops of SteamOnceUI for minutes and made every round look hung. Compiled C# does the
# identical scan in a few milliseconds.
#
#   [BLUE]::FindOnScreen($x,$y,$w,$h,$minW,$maxW)          -> double[] {centerX,centerY,width,height} | null
#   [BLUE]::FindOnScreen($x,$y,$w,$h,$minW,$maxW,$mode)    -> same, $mode: 0 blue, 1 green, 2 blue-or-green
#   [BLUE]::FindOnScreen($x,$y,$w,$h,$minW,$maxW,$mode,$minH) -> same, plus a MINIMUM BLOCK HEIGHT
#   [BLUE]::FindOnFile($path,$x,$y,$w,$h,$minW,$maxW)      -> same, coordinates are absolute in the image
#
# minH (23.10): the old hard floor of 14 px let a 119x14 BLUE TEXT BLOCK of the install dialog pass
# as a button, and the cycle clicked it (23.10 19:59:14, @852,576). Callers that know the real button
# height (Steam dialog buttons measure 31-32 px, page buttons 46 px) demand more, and a thin block is
# then SKIPPED - the scan keeps looking for a proper block instead of returning the false one.
#
# MODE exists because Steam does not use one accent color: the install/EULA/uninstall buttons are
# blue, while the separate "Steam Dialog Window" dialogs (verified: the "take a controller" nag
# after PLAY) use a GREEN button (#769505). Scanning only blue silently misses those and the round
# hangs waiting for a game that Steam never starts.
# NOTE: this file must stay ASCII-only (PowerShell 5.1 reads a BOM-less .ps1 as ANSI).
if('BLUE' -as [type]){ return }
Add-Type -AssemblyName System.Drawing
$blueSrc = @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public class BLUE{
  // 03.12: OWNERSHIP GATE. The scan reads SCREEN pixels, so any window lying on top of Steam
  // (the IDE, a terminal, the cycle's OWN console) contributes its pixels to the result. The cycle
  // then "clicks" a blue hyperlink of that foreign window - exactly what happened on 03.12 21:16
  // (round 2 clicked @1007,465 97x52 twice and the install never started).
  // Fix: the caller passes the Steam window handle; before accepting a candidate block we ask
  // Windows which window really owns the pixels at that point (WindowFromPoint) and require it to
  // be Steam (or a child of Steam). A block painted by anything else is not a Steam button.
  static IntPtr SteamHwnd=IntPtr.Zero;
  static bool GateOn=false;
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT{ public int x,y; public POINT(int a,int b){ x=a;y=b; } }
  public static void SetSteamWindow(IntPtr h){ SteamHwnd=h; GateOn=(h!=IntPtr.Zero); }
  public static void ClearSteamWindow(){ SteamHwnd=IntPtr.Zero; GateOn=false; }
  // True when the pixel at (x,y) belongs to the Steam window (or to one of its child windows).
  static bool OwnedBySteam(int x,int y){
    if(!GateOn) return true;
    IntPtr pt=WindowFromPoint(new POINT(x,y));
    if(pt==IntPtr.Zero) return false;
    // GA_ROOT of the hit window must be the Steam window. A Steam child window (CEF renders into
    // child HWNDs) has the Steam main window as its GA_ROOT, so this covers children too.
    IntPtr root=GetAncestor(pt,2);          // GA_ROOT
    if(root==IntPtr.Zero) root=pt;
    return (root==SteamHwnd);
  }
  // Steam CEF affirmative button is blue (gradient ~0x2E7BDD..0x3897EB); body text/links are not
  // this saturated, and the button is the only DENSE blue block of that size on a dialog.
  static bool IsBlue(byte[] b,int i){
    int bb=(int)b[i]; int g=(int)b[i+1]; int r=(int)b[i+2];
    return bb>150 && (bb-r)>60 && (bb-g)>30 && r<150;
  }
  // Green accent of the separate Steam dialog windows (verified #769505 = rgb 118,149,5 on the
  // "take a controller" OK button). Yellow-green is accepted, gray icons / light-blue caption are not:
  // the blue channel must stay far below green, and red must not run away from green.
  // 2026-10-23: the OLD rule (bb<110, |r-g|<40) matched ONLY that olive dialog green and silently
  // REJECTED the library PLAY button of a game page, which is a light green #81D683 = rgb 129,214,131
  // (measured on data\shots\20261023_075632_STRAY.png at 360,430). That almost broke the new
  // game_page proof, because the accent block of an installed game is exactly that button.
  // Common rule for both verified greens: green is the dominant channel (>= red) and clearly above
  // blue. White text, gray icons, light blue #1E90FF (blue dominates) and the Steam blue button all
  // fail it.
  static bool IsGreen(byte[] b,int i){
    int bb=(int)b[i]; int g=(int)b[i+1]; int r=(int)b[i+2];
    return g>110 && g>=r && (g-bb)>40 && (g-r)>-45;
  }
  static bool IsAccent(byte[] b,int i,int mode){
    if(mode==1) return IsGreen(b,i);
    if(mode==2) return IsBlue(b,i) || IsGreen(b,i);
    return IsBlue(b,i);
  }
  // A candidate is one continuous horizontal blue run of the bottom row. Accepted when the column
  // range keeps blue upwards for >=14 rows AND the resulting block is >=50% filled. The fill test is
  // what separates a button from text: the white caption in the middle of a narrow button (EULA
  // "Prinyat" 116x32) drops a single row to ~50%, but the whole block stays dense, while a text
  // line is mostly holes and stops at the empty row between lines. Thin blue text lines, the
  // full-width active-window border and blue body text are rejected by width/height.
  static double[] TestRun(byte[] buf,int stride,int py,int x1,int x2,int minW,int maxW,int mode,int minH,int offX,int offY){
    int bw=x2-x1;
    if(bw<minW||bw>maxW) return null;
    // 03.12: OWNERSHIP GATE - the block must be painted by the Steam window itself. A blue
    // hyperlink of a foreign window (IDE, terminal, the cycle's own console) must NEVER be
    // accepted as a Steam button.
    if(GateOn){
      if(!OwnedBySteam(offX+(x1+x2)/2, offY+py)) return null;
    }
    if(py>=10){
      // cheap pre-filter before the expensive walk up: a text line is thin, a real button is still
      // blue 10 px above its bottom row. Sample 25%/75% of the width - the white caption sits in
      // the middle.
      int q1=x1+(int)(bw*0.25); int q2=x1+(int)(bw*0.75);
      if(!IsAccent(buf,(py-10)*stride+q1*4,mode) && !IsAccent(buf,(py-10)*stride+q2*4,mode)) return null;
    }
    int top=py; int guard=Math.Min(py,80);
    while(top>0 && (py-top)<guard){
      int hit=0,samples=0;
      for(int qx=x1;qx<=x2;qx+=4){ samples++; if(IsAccent(buf,(top-1)*stride+qx*4,mode)) hit++; }
      if(samples==0 || (double)hit/(double)samples<0.15) break;
      top--;
    }
    int bh=py-top+1;
    if(bh<minH) return null;
    int blue=0,tot=0;
    for(int ry=top;ry<=py;ry++){ for(int qx=x1;qx<=x2;qx+=3){ tot++; if(IsAccent(buf,ry*stride+qx*4,mode)) blue++; } }
    if(tot==0 || (double)blue/(double)tot<0.5) return null;
    return new double[]{ (double)((x1+x2)/2), (double)((top+py)/2), (double)bw, (double)bh };
  }
  // Scan a byte[] of Format32bppArgb pixels (B,G,R,A) row by row, BOTTOM UP, and return the first
  // (i.e. lowest) accepted block. Runs are built per row with gaps <=3 px merged, so one stray
  // pixel of another window can never inflate the width of a button.
  static double[] Scan(byte[] buf,int stride,int w,int h,int offX,int offY,int minW,int maxW,int mode,int minH){
    for(int py=h-1;py>=0;py--){
      int s=-1,last=-1;
      for(int px=0;px<=w;px++){
        bool bl=(px<w) && IsAccent(buf,py*stride+px*4,mode);
        if(bl){ if(s<0) s=px; last=px; continue; }
        if(s<0) continue;
        if(px<w && (px-last)<=3) continue;
        double[] r=TestRun(buf,stride,py,s,last,minW,maxW,mode,minH,offX,offY);
        s=-1;
        if(r!=null){ r[0]+=offX; r[1]+=offY; return r; }
      }
    }
    return null;
  }
  // Crop [x0,y0,w,h] out of an already-locked 32bpp source by pure memcpy of rows: no DrawImage, so
  // no resampling and no color shift. offX/offY shift the answer to absolute coordinates.
  static double[] AnalyzeRegion(Bitmap src,int x0,int y0,int w,int h,int offX,int offY,int minW,int maxW,int mode,int minH){
    if(w<=10||h<=10) return null;
    int sw=src.Width, sh=src.Height;
    if(x0<0) x0=0; if(y0<0) y0=0;
    if(x0+w>sw) w=sw-x0; if(y0+h>sh) h=sh-y0;
    if(w<=10||h<=10) return null;
    BitmapData d;
    try{ d=src.LockBits(new Rectangle(0,0,sw,sh),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb); }
    catch{ return null; }
    int sstride=Math.Abs(d.Stride);
    byte[] sbuf=new byte[sstride*sh];
    try{ Marshal.Copy(d.Scan0,sbuf,0,sbuf.Length); } finally { src.UnlockBits(d); }
    int stride=w*4;
    byte[] buf=new byte[stride*h];
    for(int ry=0;ry<h;ry++){ Array.Copy(sbuf,(y0+ry)*sstride+x0*4,buf,ry*stride,stride); }
    return Scan(buf,stride,w,h,offX,offY,minW,maxW,mode,minH);
  }
  public static double[] FindOnScreen(int x0,int y0,int w,int h,int minW,int maxW){
    return FindOnScreen(x0,y0,w,h,minW,maxW,0,14);
  }
  public static double[] FindOnScreen(int x0,int y0,int w,int h,int minW,int maxW,int mode){
    return FindOnScreen(x0,y0,w,h,minW,maxW,mode,14);
  }
  public static double[] FindOnScreen(int x0,int y0,int w,int h,int minW,int maxW,int mode,int minH){
    if(w<=10||h<=10) return null;
    if(x0<0) x0=0; if(y0<0) y0=0;
    using(Bitmap bmp=new Bitmap(w,h,PixelFormat.Format32bppArgb)){
      using(Graphics g=Graphics.FromImage(bmp)){
        g.CopyFromScreen(x0,y0,0,0,new Size(w,h),CopyPixelOperation.SourceCopy);
      }
      return AnalyzeRegion(bmp,0,0,w,h,x0,y0,minW,maxW,mode,minH);
    }
  }
  public static double[] FindOnFile(string path,int x0,int y0,int w,int h,int minW,int maxW){
    return FindOnFile(path,x0,y0,w,h,minW,maxW,0,14);
  }
  public static double[] FindOnFile(string path,int x0,int y0,int w,int h,int minW,int maxW,int mode){
    return FindOnFile(path,x0,y0,w,h,minW,maxW,mode,14);
  }
  public static double[] FindOnFile(string path,int x0,int y0,int w,int h,int minW,int maxW,int mode,int minH){
    if(!System.IO.File.Exists(path)) return null;
    bool gate=GateOn; GateOn=false;          // offline: no windows, the gate must not apply
    try{
      using(Bitmap full=new Bitmap(path)){
        return AnalyzeRegion(full,x0,y0,w,h,x0,y0,minW,maxW,mode,minH);
      }
    } finally { GateOn=gate; }
  }
}
"@
Add-Type -TypeDefinition $blueSrc -ReferencedAssemblies ([System.Drawing.Bitmap].Assembly.Location)
