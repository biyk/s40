param(
  [Parameter(Mandatory = $true)][string]$Path,
  [string]$Points = '40,183;60,243;243,178;215,62;360,430;375,431;30,100',
  [string]$Rects = '0,300,700,300',
  [int]$MinW = 60, [int]$MaxW = 400, [int]$Mode = 2
)
. (Join-Path $PSScriptRoot 'blue_btn.ps1')
Add-Type -AssemblyName System.Drawing
$png = (Resolve-Path $Path).Path
$bmp = New-Object System.Drawing.Bitmap $png
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('image ' + $bmp.Width + 'x' + $bmp.Height + '  ' + $Path)
foreach ($pt in ($Points -split ';')) {
  $p = $pt.Split(',')
  $x = [int]$p[0]; $y = [int]$p[1]
  if ($x -ge $bmp.Width -or $y -ge $bmp.Height) { $rows.Add('point ' + $pt + ' OUT OF IMAGE'); continue }
  $c = $bmp.GetPixel($x, $y)
  $rows.Add('px ' + $x + ',' + $y + ' = #' + ('{0:X2}{1:X2}{2:X2}' -f $c.R, $c.G, $c.B) + ' rgb ' + $c.R + ',' + $c.G + ',' + $c.B)
}
foreach ($rc in ($Rects -split ';')) {
  $p = $rc.Split(',')
  $a = [BLUE]::FindOnFile($png, [int]$p[0], [int]$p[1], [int]$p[2], [int]$p[3], $MinW, $MaxW, $Mode)
  if ($null -eq $a) {
    $rows.Add('rect ' + $rc + ' mode=' + $Mode + ' minW=' + $MinW + ' -> NONE')
  } else {
    $rows.Add('rect ' + $rc + ' mode=' + $Mode + ' minW=' + $MinW + ' -> center ' + [int]$a[0] + ',' + [int]$a[1] + ' size ' + [int]$a[2] + 'x' + [int]$a[3])
  }
}
$bmp.Dispose()
$dst = Join-Path $PSScriptRoot '_diag_px.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
