# Convierte Optimizador.ps1 en Optimizador.exe con el logo de emmdevcode (opcional).
# Uso: doble clic en CREAR_EXE.bat  (necesita internet la primera vez)
# Nota: los .exe hechos con ps2exe a veces son marcados como falso positivo por antivirus.
#       Si pasa, usa INICIAR.bat, que hace exactamente lo mismo.

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# ---- 1. Generar icono.ico con el logo </> (degradado violeta -> azul)
function New-LogoBitmap([int]$Size) {
    $grad = New-Object System.Windows.Media.LinearGradientBrush
    $grad.StartPoint = '0,0'; $grad.EndPoint = '1,1'
    $grad.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.Color]::FromRgb(0x8B, 0x5C, 0xF6)), 0))
    $grad.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.Color]::FromRgb(0x3B, 0x82, 0xF6)), 1))
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $Size; $b.Height = $Size; $b.Background = $grad
    $b.CornerRadius = New-Object System.Windows.CornerRadius ($Size * 0.24)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = '</>'; $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'
    $t.FontWeight = [System.Windows.FontWeights]::Bold; $t.FontSize = $Size * 0.36
    $t.Foreground = [System.Windows.Media.Brushes]::White
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $b.Child = $t
    $b.Measure((New-Object System.Windows.Size $Size, $Size)); $b.Arrange((New-Object System.Windows.Rect 0, 0, $Size, $Size))
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($b)
    return $bmp
}
function Get-IconEntry([int]$Size) {
    $bmp = New-LogoBitmap $Size
    if ($Size -ge 256) {
        # 256 px: PNG comprimido (estandar desde Windows Vista)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $ms = New-Object System.IO.MemoryStream; $enc.Save($ms)
        return , $ms.ToArray()
    }
    # tamanos chicos: BMP de 32 bits (lo entiende cualquier programa)
    $conv = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap ($bmp, [System.Windows.Media.PixelFormats]::Bgra32, $null, 0)
    $stride = $Size * 4
    $px = New-Object byte[] ($stride * $Size)
    $conv.CopyPixels($px, $stride, 0)
    $maskStride = [int]([math]::Ceiling($Size / 32.0) * 4)
    $ms = New-Object System.IO.MemoryStream
    $w = New-Object System.IO.BinaryWriter $ms
    $w.Write([uint32]40); $w.Write([int32]$Size); $w.Write([int32]($Size * 2)); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]0); $w.Write([uint32]($px.Length + $maskStride * $Size)); $w.Write([int32]0); $w.Write([int32]0); $w.Write([uint32]0); $w.Write([uint32]0)
    for ($y = $Size - 1; $y -ge 0; $y--) { $w.Write($px, $y * $stride, $stride) }
    $w.Write((New-Object byte[] ($maskStride * $Size)))
    $w.Flush()
    return , $ms.ToArray()
}
$sizes = 16, 32, 48, 256
$entries = foreach ($s in $sizes) { , (Get-IconEntry $s) }
$ico = New-Object System.IO.MemoryStream
$w = New-Object System.IO.BinaryWriter $ico
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $len = $entries[$i].Length
    $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$len); $w.Write([uint32]$offset)
    $offset += $len
}
foreach ($e in $entries) { $w.Write($e) }
$w.Flush()
[System.IO.File]::WriteAllBytes((Join-Path $PSScriptRoot 'icono.ico'), $ico.ToArray())
Write-Host "Icono creado: icono.ico" -ForegroundColor Green

# ---- 2. Compilar el .exe
if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    Write-Host "Instalando ps2exe (solo la primera vez)..." -ForegroundColor Cyan
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser | Out-Null
    Install-Module ps2exe -Scope CurrentUser -Force
}
Import-Module ps2exe
Invoke-ps2exe -inputFile '.\Optimizador.ps1' -outputFile '.\emmdevcode-Optimizer.exe' -iconFile '.\icono.ico' `
    -requireAdmin -noConsole -STA -title 'emmdevcode PC Optimizer' -product 'emmdevcode PC Optimizer' `
    -company 'emmdevcode' -copyright 'emmdevcode' -version '2.1.0.0'
Write-Host "Listo: emmdevcode-Optimizer.exe creado en $PSScriptRoot" -ForegroundColor Green
Read-Host "Enter para salir"
