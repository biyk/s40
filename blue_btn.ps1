# blue_btn.ps1 (ASCII only) - the blue-affirmative-button scanner, shared by SteamOnceUI.ps1 (live
# screen) and test_btn.ps1 (offline regression on saved PNGs), so the test really covers the code
# the cycle runs.
#
# WHY C#: the scan touches every pixel of a ~620x420 rect. In PowerShell (even reading a LockBits
# buffer through a function) one scan of a rect WITHOUT a button took 215 SECONDS, which froze the
# "wait 45 s" loops of SteamOnceUI for minutes and made every round look hung. Compiled C# does the
# identical scan in a few milliseconds.
#
#   [BLUE]::FindOnScreen($x,$y,$w,$h,$minW,$maxW)   -> double[] {centerX,centerY,width,height} | null
#   [BLUE]::FindOnFile($path,$x,$y,$w,$h,$minW,$maxW) -> same, coordinates are absolute in the image
if('BLUE' -as [type]){ return }
Add-Type -AssemblyName System.Drawing
$blueSrc = @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public class BLUE{
  // Steam CEF affirmative button is blue (gradient ~0x2E7BDD..0x3897EB); body text/links are not
  // this saturated, and the button is the only DENSE blue block of that size on a dialog.
  static bool IsBlue(byte[] b,int i){
    int bb=(int)b[i]; int g=(int)b[i+1]; int r=(int)b[i+2];
    return bb>150 && (bb-r)>60 && (bb-g)>30 && r<150;
  }
  // A candidate is one continuous horizontal blue run of the bottom row. Accepted when the column
  // range keeps blue upwards for >=14 rows AND the resulting block is >=50% filled. The fill test is
  // what separates a button from text: the white caption in the middle of a narrow button (EULA
  // "Prinyat" 116x32) drops a single row to ~50%, but the whole block stays dense, while a text
  // line is mostly holes and stops at the empty row between lines. Thin blue text lines, the
  // full-width active-window border and blue body text are rejected by width/height.
  static double[] TestRun(byte[] buf,int stride,int py,int x1,int x2,int minW,int maxW){
    int bw=x2-x1;
    if(bw<minW||bw>maxW) return null;
    if(py>=10){
      // cheap pre-filter before the expensive walk up: a text line is thin, a real button is still
      // blue 10 px above its bottom row. Sample 25%/75% of the width - the white caption sits in
      // the middle.
      int q1=x1+(int)(bw*0.25); int q2=x1+(int)(bw*0.75);
      if(!IsBlue(buf,(py-10)*stride+q1*4) && !IsBlue(buf,(py-10)*stride+q2*4)) return null;
    }
    int top=py; int guard=Math.Min(py,80);
    while(top>0 && (py-top)<guard){
      int hit=0,samples=0;
      for(int qx=x1;qx<=x2;qx+=4){ samples++; if(IsBlue(buf,(top-1)*stride+qx*4)) hit++; }
      if(samples==0 || (double)hit/(double)samples<0.15) break;
      top--;
    }
    int bh=py-top+1;
    if(bh<14) return null;
    int blue=0,tot=0;
    for(int ry=top;ry<=py;ry++){ for(int qx=x1;qx<=x2;qx+=3){ tot++; if(IsBlue(buf,ry*stride+qx*4)) blue++; } }
    if(tot==0 || (double)blue/(double)tot<0.5) return null;
    return new double[]{ (double)((x1+x2)/2), (double)((top+py)/2), (double)bw, (double)bh };
  }
  // Scan a byte[] of Format32bppArgb pixels (B,G,R,A) row by row, BOTTOM UP, and return the first
  // (i.e. lowest) accepted block. Runs are built per row with gaps <=3 px merged, so one stray
  // pixel of another window can never inflate the width of a button.
  static double[] Scan(byte[] buf,int stride,int w,int h,int offX,int offY,int minW,int maxW){
    for(int py=h-1;py>=0;py--){
      int s=-1,last=-1;
      for(int px=0;px<=w;px++){
        bool bl=(px<w) && IsBlue(buf,py*stride+px*4);
        if(bl){ if(s<0) s=px; last=px; continue; }
        if(s<0) continue;
        if(px<w && (px-last)<=3) continue;
        double[] r=TestRun(buf,stride,py,s,last,minW,maxW);
        s=-1;
        if(r!=null){ r[0]+=offX; r[1]+=offY; return r; }
      }
    }
    return null;
  }
  // Crop [x0,y0,w,h] out of an already-locked 32bpp source by pure memcpy of rows: no DrawImage, so
  // no resampling and no color shift. offX/offY shift the answer to absolute coordinates.
  static double[] AnalyzeRegion(Bitmap src,int x0,int y0,int w,int h,int offX,int offY,int minW,int maxW){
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
    return Scan(buf,stride,w,h,offX,offY,minW,maxW);
  }
  public static double[] FindOnScreen(int x0,int y0,int w,int h,int minW,int maxW){
    if(w<=10||h<=10) return null;
    if(x0<0) x0=0; if(y0<0) y0=0;
    using(Bitmap bmp=new Bitmap(w,h,PixelFormat.Format32bppArgb)){
      using(Graphics g=Graphics.FromImage(bmp)){
        g.CopyFromScreen(x0,y0,0,0,new Size(w,h),CopyPixelOperation.SourceCopy);
      }
      return AnalyzeRegion(bmp,0,0,w,h,x0,y0,minW,maxW);
    }
  }
  public static double[] FindOnFile(string path,int x0,int y0,int w,int h,int minW,int maxW){
    if(!System.IO.File.Exists(path)) return null;
    using(Bitmap full=new Bitmap(path)){
      return AnalyzeRegion(full,x0,y0,w,h,x0,y0,minW,maxW);
    }
  }
}
"@
Add-Type -TypeDefinition $blueSrc -ReferencedAssemblies ([System.Drawing.Bitmap].Assembly.Location)
