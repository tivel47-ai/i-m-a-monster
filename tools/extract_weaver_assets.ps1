param([string]$Root = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies @("System.Drawing.Common","System.Drawing.Primitives","System.Private.Windows.GdiPlus","System.Private.Windows.Core","System.Runtime","System.Collections") -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
public static class WeaverArt {
    const double Elevation=72*Math.PI/180, Yaw=-0.178, Pixels=7;
    const double Left=-80, Top=-50;
    static Bitmap Source, Dest;
    static PointF P(double x,double y,double z) {
        double X=x*Math.Cos(Yaw)-y*Math.Sin(Yaw), Y=x*Math.Sin(Yaw)+y*Math.Cos(Yaw);
        return new PointF((float)((X-Left)*Pixels),(float)((Math.Sin(Elevation)*Y-Math.Cos(Elevation)*z-Top)*Pixels));
    }
    static PointF S(double x,double y) { return new PointF((float)x,(float)y); }
    static Color Sample(double x,double y,double light=1) {
        int ix=Math.Max(0,Math.Min(Source.Width-2,(int)x)), iy=Math.Max(0,Math.Min(Source.Height-2,(int)y));
        double u=Math.Max(0,Math.Min(1,x-ix)), v=Math.Max(0,Math.Min(1,y-iy));
        Color a=Source.GetPixel(ix,iy),b=Source.GetPixel(ix+1,iy),c=Source.GetPixel(ix,iy+1),d=Source.GetPixel(ix+1,iy+1);
        return Color.FromArgb(Math.Min(255,(int)(light*(a.R*(1-u)*(1-v)+b.R*u*(1-v)+c.R*(1-u)*v+d.R*u*v))),
          Math.Min(255,(int)(light*(a.G*(1-u)*(1-v)+b.G*u*(1-v)+c.G*(1-u)*v+d.G*u*v))),
          Math.Min(255,(int)(light*(a.B*(1-u)*(1-v)+b.B*u*(1-v)+c.B*(1-u)*v+d.B*u*v))));
    }
    // Project individual textured planar faces; their world vertices, not source image angles, define geometry.
    static void Face(PointF a,PointF b,PointF c,PointF d, PointF sa,PointF sb,PointF sc,PointF sd,double light=1) {
        double ux=b.X-a.X,uy=b.Y-a.Y,vx=d.X-a.X,vy=d.Y-a.Y,det=ux*vy-uy*vx;
        int xmin=Math.Max(0,(int)Math.Floor(Math.Min(Math.Min(a.X,b.X),Math.Min(c.X,d.X)))), xmax=Math.Min(Dest.Width-1,(int)Math.Ceiling(Math.Max(Math.Max(a.X,b.X),Math.Max(c.X,d.X))));
        int ymin=Math.Max(0,(int)Math.Floor(Math.Min(Math.Min(a.Y,b.Y),Math.Min(c.Y,d.Y)))), ymax=Math.Min(Dest.Height-1,(int)Math.Ceiling(Math.Max(Math.Max(a.Y,b.Y),Math.Max(c.Y,d.Y))));
        for(int y=ymin;y<=ymax;y++) for(int x=xmin;x<=xmax;x++) {
            double u=((x+.5-a.X)*vy-(y+.5-a.Y)*vx)/det,v=(ux*(y+.5-a.Y)-uy*(x+.5-a.X))/det;
            if(u<-.001||u>1.001||v<-.001||v>1.001)continue;
            double sx=sa.X*(1-u)*(1-v)+sb.X*u*(1-v)+sc.X*u*v+sd.X*(1-u)*v;
            double sy=sa.Y*(1-u)*(1-v)+sb.Y*u*(1-v)+sc.Y*u*v+sd.Y*(1-u)*v;
            Dest.SetPixel(x,y,Sample(sx,sy,light));
        }
    }
    static void Tri(PointF a,PointF b,PointF c,PointF sa,PointF sb,PointF sc) {
        double ux=b.X-a.X,uy=b.Y-a.Y,vx=c.X-a.X,vy=c.Y-a.Y,det=ux*vy-uy*vx;
        for(int y=Math.Max(0,(int)Math.Floor(Math.Min(a.Y,Math.Min(b.Y,c.Y))));y<=Math.Min(Dest.Height-1,(int)Math.Ceiling(Math.Max(a.Y,Math.Max(b.Y,c.Y))));y++)
          for(int x=Math.Max(0,(int)Math.Floor(Math.Min(a.X,Math.Min(b.X,c.X))));x<=Math.Min(Dest.Width-1,(int)Math.Ceiling(Math.Max(a.X,Math.Max(b.X,c.X))));x++) {
            double u=((x+.5-a.X)*vy-(y+.5-a.Y)*vx)/det,v=(ux*(y+.5-a.Y)-uy*(x+.5-a.X))/det;
            if(u<-.001||v<-.001||u+v>1.001)continue;
            Dest.SetPixel(x,y,Sample(sa.X*(1-u-v)+sb.X*u+sc.X*v,sa.Y*(1-u-v)+sb.Y*u+sc.Y*v));
        }
    }
    static void Wall(double l,double r,double front,double e) {
        const double plinth=13;
        Face(P(l,front,e),P(r,front,e),P(r,front,plinth),P(l,front,plinth),S(280,544),S(597,492),S(597,552),S(280,601));
        // Sample an unobstructed section of masonry, excluding the loom in the source foreground.
        for(int i=0;i<4;i++) {
            double a=l+(r-l)*i/4,b=l+(r-l)*(i+1)/4;
            Face(P(a,front,plinth),P(b,front,plinth),P(b,front,0),P(a,front,0),S(536,562),S(596,552),S(596,591),S(536,602));
        }
    }
    public static void Building(Bitmap source,string path) {
        Source=source; using(Dest=new Bitmap(1120,840,PixelFormat.Format32bppArgb)) {
            const double back=-4, front=53.6, eave=59, ridge=111, mid=(back+front)/2;
            const double leftVerge=-65.35, rightVerge=67, backEdge=back-2, frontEdge=front+0.85;
            const double pitch=(ridge-eave)/(front-mid);
            const double backEave=eave-pitch*(back-backEdge), frontEave=eave-pitch*(frontEdge-front);
            // Timber and plinth of the exposed end, with continuous boards up to the verge.
            Face(P(-65,back,eave),P(-65,front,eave),P(-65,front,9),P(-65,back,9),
                S(186,221),S(270,539),S(267,612),S(180,311),1.04);
            Face(P(-65,back,9),P(-65,front,9),P(-65,front,0),P(-65,back,0),
                S(180,311),S(267,612),S(270,632),S(176,327));
            Tri(P(-65,back,eave),P(-65,mid,ridge),P(-65,front,eave),S(184,229),S(209,322),S(256,531));
            // The door frame and the separate leaves share the facade's projected sill.
            Wall(-65,-12,front,eave);
            Face(P(-12,front,eave),P(12,front,eave),P(12,front,0),P(-12,front,0),
                S(598,492),S(755,469),S(755,570),S(598,594));
            Wall(12,65,front,eave);
            // Separate light on the two roof planes and a fascia below the front eave.
            Face(P(leftVerge,frontEdge,frontEave),P(rightVerge,frontEdge,frontEave),
                P(rightVerge,frontEdge,frontEave-3),P(leftVerge,frontEdge,frontEave-3),
                S(280,539),S(1227,382),S(1227,390),S(280,546),0.82);
            Face(P(leftVerge,backEdge,backEave),P(rightVerge,backEdge,backEave),P(rightVerge,mid,ridge),P(leftVerge,mid,ridge),
                S(179,205),S(1102,33),S(1171,107),S(234,275),0.87);
            Face(P(leftVerge,mid,ridge),P(rightVerge,mid,ridge),P(rightVerge,frontEdge,frontEave),P(leftVerge,frontEdge,frontEave),
                S(234,275),S(1171,107),S(1229,386),S(277,542),1.06);
            Dest.Save(path,ImageFormat.Png);
        }
    }
    public static void Door(Bitmap source,string path) {
        Source=source; using(Dest=new Bitmap(128,100,PixelFormat.Format32bppArgb)) {
            Face(S(0,0),S(128,0),S(128,100),S(0,100),S(620,498),S(743,477),S(743,566),S(620,586),1.12);
            Dest.Save(path,ImageFormat.Png);
        }
    }
    public static void Cut(Bitmap source,string path,int[] box,int[][] polygons) {
        int x=box[0],y=box[1],w=box[2],h=box[3];
        using(var mask=new Bitmap(w,h,PixelFormat.Format32bppArgb)) using(var output=new Bitmap(w,h,PixelFormat.Format32bppArgb)) {
            using(var g=Graphics.FromImage(mask)){g.SmoothingMode=SmoothingMode.AntiAlias;foreach(int[] p in polygons){PointF[] q=new PointF[p.Length/2];for(int i=0;i<q.Length;i++)q[i]=new PointF(p[2*i]-x,p[2*i+1]-y);g.FillPolygon(Brushes.White,q);}}
            for(int j=0;j<h;j++)for(int i=0;i<w;i++){int a=mask.GetPixel(i,j).A;if(a>0){Color c=source.GetPixel(x+i,y+j);output.SetPixel(i,j,Color.FromArgb(a,c.R,c.G,c.B));}}
            output.Save(path,ImageFormat.Png);
        }
    }
}
"@
$ref=[Drawing.Bitmap]::new((Join-Path $Root 'docs/environment_references/mission-01-weaver-approved.png'))
if($ref.Width -ne 1402 -or $ref.Height -ne 1122){throw 'Unexpected approved reference dimensions'}
$out=Join-Path $Root 'assets/sprites/buildings/weaver'; New-Item -ItemType Directory -Force $out | Out-Null
[WeaverArt]::Building($ref,(Join-Path $out 'exterior.png'))
[WeaverArt]::Door($ref,(Join-Path $out 'door.png'))
function Cut($name,[int[]]$box,[int[][]]$polys) {
 if($polys[0].Length -eq 1){$polys=,([int[]]($polys|ForEach-Object {$_[0]}))}
 [WeaverArt]::Cut($ref,(Join-Path $out "$name.png"),$box,$polys)
}
Cut 'awning' @(794,389,431,247) @(
 @(799,458,1214,391,1220,465,1200,472,1202,580,1187,583,1179,575,1180,492,1153,498,1150,551,1137,556,1086,564,1080,524,1062,526,1059,556,1049,576,1027,584,1008,582,996,573,994,556,964,561,963,597,951,598,949,561,941,567,941,579,926,592,905,594,891,584,885,573,886,547,860,550,859,560,852,561,853,627,837,632,829,626,827,544,815,533)
)
Cut 'loom' @(300,585,242,300) @(
 @(306,624,313,609,328,607,331,619,493,597,495,588,508,588,515,603,524,605,526,616,516,625,521,697,526,700,526,716,515,719,515,733,529,760,536,780,533,810,534,850,529,856,517,856,516,827,505,830,507,841,351,862,351,881,331,881,328,868,329,844,320,837,317,811,313,800,312,773,307,763,309,744,309,734,305,730,305,710,309,704,308,638)
)
Cut 'stool' @(392,842,83,86) @(
 @(395,856,462,843,472,867,471,880,459,882,460,906,454,914,449,912,441,884,421,889,420,916,411,924,406,922,407,891,401,884)
)
Cut 'rack-back' @(846,591,307,177) @(
 @(850,650,859,649,861,638,874,636,879,643,1120,605,1122,596,1134,593,1141,603,1151,606,1148,618,1140,620,1144,720,1135,726,1129,724,1127,636,1118,633,1117,700,1111,710,1083,709,1073,716,1056,715,1048,705,1046,719,1021,727,1008,724,997,712,988,733,957,736,945,728,939,721,928,732,903,727,890,719,881,680,875,667,879,760,868,766,860,761,862,664,851,662)
)
Cut 'rack-front' @(861,729,297,200) @(
 @(864,786,871,782,874,770,885,768,891,778,1120,745,1122,736,1135,734,1140,745,1151,749,1150,757,1140,761,1142,887,1136,894,1128,890,1126,775,1116,772,1116,834,1107,851,1084,852,1075,857,1052,859,1034,852,1022,845,1013,878,988,876,976,870,965,856,957,883,938,884,916,879,905,870,899,827,892,801,893,916,883,925,874,920,877,800,864,799)
)
Cut 'flax' @(1148,719,76,165) @(
 @(1179,722,1193,719,1212,729,1220,747,1217,767,1209,783,1202,809,1202,829,1211,854,1218,871,1208,879,1188,874,1175,878,1153,871,1161,844,1174,820,1173,793,1160,773,1156,751,1160,735)
)
$ref.Dispose()

