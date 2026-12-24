# Makes the images for the README, notifications and the window from the original picture on Windows.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore
$root = Split-Path -Parent $PSScriptRoot
$source = [Windows.Media.Imaging.BitmapFrame]::Create([Uri](Join-Path $root 'assets/source/andon.png'))
$sizes = 16,20,24,32,40,48,64,96,128,256
$pngs = @(@{ Size = 192; Path = 'assets/andon-192.png' }, @{ Size = 96; Path = 'andon.png' })
$ico = [IO.MemoryStream]::new()
$writer = [IO.BinaryWriter]::new($ico)
$writer.Write([uint16]0)
$writer.Write([uint16]1)
$writer.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
function Get-ScaledImage([int]$Size) {
    $ratio = $Size / $source.PixelWidth
    return [Windows.Media.Imaging.TransformedBitmap]::new($source, [Windows.Media.ScaleTransform]::new($ratio, $ratio))
}
foreach ($item in $pngs) {
    $png = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create((Get-ScaledImage $item.Size)))
    $stream = [IO.MemoryStream]::new()
    $png.Save($stream)
    [IO.File]::WriteAllBytes((Join-Path $root $item.Path), $stream.ToArray())
    $stream.Dispose()
}
foreach ($size in $sizes) {
    $scaled = Get-ScaledImage $size
    # Uses 32-bit DIBs, which Icon.ToBitmap of Windows PowerShell 5.1 can read too.
    $pixels = [Windows.Media.Imaging.FormatConvertedBitmap]::new($scaled, [Windows.Media.PixelFormats]::Bgra32, $null, 0)
    $stride = 4 * $size
    $maskStride = 4 * [int][Math]::Ceiling($size / 32)
    $data = [byte[]]::new($stride * $size)
    $pixels.CopyPixels($data, $stride, 0)
    $bytes = [byte[]]::new(40 + ($stride + $maskStride) * $size)
    [BitConverter]::GetBytes([int]40).CopyTo($bytes, 0)
    [BitConverter]::GetBytes([int]$size).CopyTo($bytes, 4)
    [BitConverter]::GetBytes([int](2 * $size)).CopyTo($bytes, 8)
    $bytes[12] = 1
    $bytes[14] = 32
    for ($y = 0; $y -lt $size; $y++) {
        $row = ($size - 1 - $y) * $stride
        [Array]::Copy($data, $row, $bytes, (40 + $y * $stride), $stride)
        for ($x = 0; $x -lt $size; $x++) {
            if ($data[$row + 4 * $x + 3] -eq 0) {
                $pos = 40 + $size * $stride + $y * $maskStride + ($x -shr 3)
                $bytes[$pos] = $bytes[$pos] -bor (128 -shr ($x % 8))
            }
        }
    }
    $writer.Write([byte]($size % 256))
    $writer.Write([byte]($size % 256))
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]32)
    $writer.Write([uint32]$bytes.Length)
    $writer.Write([uint32]$offset)
    $next = $ico.Position
    $ico.Position = $offset
    $writer.Write($bytes)
    $offset = $ico.Position
    $ico.Position = $next
}
[IO.File]::WriteAllBytes((Join-Path $root 'andon.ico'), $ico.ToArray())
$writer.Dispose()
