param([string]$Root = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies @("System.Drawing.Common","System.Drawing.Primitives","System.Private.Windows.GdiPlus","System.Private.Windows.Core","System.Runtime","System.Collections") -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
public static class CarpenterCut {
 public static void Save(Bitmap source,string path, int[] box, int[][] polys, bool chips) {
  int x=box[0], y=box[1], w=box[2], h=box[3];
  using(var mask=new Bitmap(w,h,PixelFormat.Format32bppArgb))
  using(var result=new Bitmap(w,h,PixelFormat.Format32bppArgb)) {
   using(var g=Graphics.FromImage(mask)){
    g.SmoothingMode=SmoothingMode.AntiAlias; g.Clear(Color.Transparent);
    foreach(var poly in polys) {
     var pts=new PointF[poly.Length/2]; for(int i=0;i<pts.Length;i++)pts[i]=new PointF(poly[2*i]-x,poly[2*i+1]-y);
     g.FillPolygon(Brushes.White,pts);
    }
   }
   for(int j=0;j<h;j++) for(int i=0;i<w;i++){
    var s=source.GetPixel(x+i,y+j); int a=mask.GetPixel(i,j).A*s.A/255;
    if(chips){double strength=Math.Min((s.R-130)/37.0,(s.R-s.B-12)/17.0); a=(int)(a*Math.Max(0,Math.Min(1,strength)));}
    if(a>0)result.SetPixel(i,j,Color.FromArgb(a,s.R,s.G,s.B));
   }
   result.Save(path,ImageFormat.Png);
  }
 }
}
"@
$source=[Drawing.Bitmap]::new((Join-Path $Root 'docs/environment_references/mission-01-carpenter-approved.png'))
if($source.Width -ne 1366 -or $source.Height -ne 1152){throw 'Unexpected approved reference dimensions'}
$out=Join-Path $Root 'assets/sprites/buildings/carpenter'
New-Item -ItemType Directory -Force $out | Out-Null
function Cut($name,[int[]]$box,[int[][]]$polys,[bool]$chips=$false){
 if($polys[0].Length -eq 1){$single=[int[]]($polys | ForEach-Object {$_[0]}); $polys=,$single}
 [CarpenterCut]::Save($source,(Join-Path $out "$name.png"),$box,$polys,$chips)
}
# Pixel coordinates of the approved reference; no redraw or palette adjustment.
Cut 'exterior' @(190,28,1033,614) @(
 @(254,34,1040,95,1046,105,1042,174,1217,207,1181,513,1170,514,1170,606,1162,613,1144,610,1143,527,1134,593,1132,619,1123,628,1109,630,1097,624,1090,614,1086,630,1073,635,1062,633,1050,626,1047,613,1037,614,1036,630,1021,630,1020,617,971,617,970,632,957,633,956,619,944,616,945,605,922,611,911,606,908,519,865,522,854,534,854,527,849,574,842,587,840,600,826,605,811,600,807,578,797,575,795,587,789,595,766,600,749,592,741,579,552,579,549,596,533,597,521,592,519,529,498,526,497,471,468,472,468,482,470,515,468,532,461,534,462,593,448,601,437,598,432,537,316,546,315,598,303,607,289,604,288,565,278,565,271,553,267,527,268,489,247,493,243,515,231,520,210,518,210,389,196,384,215,282,231,183,242,100),
 # Rear wall visible between workstations, and the lathe's curved spring/cord and treadle.
 @(242,393,905,430,909,489,870,488,866,460,497,438,497,476,470,472,455,462,295,457,285,446,269,455,270,485,243,485),
 @(270,444,280,428,300,419,347,406,391,403,401,409,397,419,382,422,348,420,310,431,289,447,287,462,293,468,288,485,284,500,272,498,270,479,264,464),
 @(387,418,392,418,394,480,392,522,385,575,420,573,423,583,418,599,354,604,347,595,345,578,381,575,386,520),
 @(946,479,1180,514,1167,610,1139,612,1140,528,1124,514,1105,504,1082,501,1065,506,1055,523,1041,506,974,487)
)
Cut 'sawhorse' @(350,708,294,181) @(
 @(361,754,369,746,391,743,392,736,416,734,420,739,572,719,574,713,596,711,600,716,611,716,620,724,625,742,625,754,620,763,607,768,605,785,622,823,635,835,628,842,612,846,605,834,600,850,589,856,574,855,575,808,565,789,550,810,544,805,558,779,437,791,436,804,452,850,455,870,439,875,421,841,420,876,410,884,395,879,396,828,388,834,374,845,363,838,365,828,381,797,367,792,361,782)
)
Cut 'chopping-block' @(731,670,132,142) @(
 @(763,708,782,702,845,674,852,672,858,675,857,684,798,718,801,732,817,745,820,765,817,785,813,797,803,800,788,803,769,804,750,799,739,790,736,767,738,742,745,724)
)
Cut 'offcuts' @(806,741,143,145) @(
 @(812,804,874,746,884,749,888,757,844,802,901,773,911,778,912,790,856,814,833,825,819,830,811,824),
 @(848,850,925,816,935,816,938,822,935,830,859,859,850,858),
 @(862,870,933,831,941,832,942,842,936,848,869,881,862,879)
)
Cut 'stool' @(961,708,96,118) @(
 @(976,733,985,721,999,716,1015,715,1030,721,1038,734,1042,744,1040,759,1051,790,1044,799,1036,792,1022,778,1021,816,1013,823,1005,818,1004,780,987,776,976,797,970,804,964,798,966,782,974,759,973,746)
)
Cut 'fence-left' @(139,443,77,543) @(
 @(181,450,199,449,210,457,208,484,204,522,200,600,190,602,189,636,181,642,177,745,185,746,184,772,175,781,169,879,178,881,181,905,179,969,173,984,147,981,143,961,147,897,150,877,157,875,161,782,154,779,154,751,160,737,165,737,174,640,164,634,165,605,170,597,179,597,189,487,181,482)
)
Cut 'fence-front' @(174,913,152,125) @(
 @(175,919,286,942,285,929,292,925,309,927,320,938,321,1030,298,1034,287,1028,286,991,178,965,176,951,286,976,286,960,175,938)
)
Cut 'fence-right' @(966,955,44,114) @(
 @(972,961,996,958,1005,967,1007,1054,1001,1064,977,1064,970,1055)
)
Cut 'shavings' @(465,573,350,327) @(
 @(488,589,549,577,637,581,671,612,639,639,527,639,491,620),
 @(468,844,506,819,544,829,561,855,548,893,476,895),
 @(699,755,730,731,739,761,742,783,806,806,812,831,759,828,709,789)
) $true
$source.Dispose()