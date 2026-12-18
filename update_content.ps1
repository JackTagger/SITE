# Scans Content folders and writes Content\manifest.js (file lists + copy of site.json)
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$c = Join-Path $root 'Content'
function Files($sub, $exts) {
  $d = Join-Path $c $sub
  if (-not (Test-Path -LiteralPath $d)) { return ,@() }
  ,@(Get-ChildItem -LiteralPath $d -File | Where-Object { $exts -contains $_.Extension.ToLower() } | Sort-Object Name | ForEach-Object { $_.Name })
}
$img = '.jpg','.jpeg','.png','.webp'
$vid = '.mp4','.webm'
$data = [ordered]@{
  static  = Files 'Static' $img
  video   = Files 'Video' ($img + $vid)
  uevideo = Files 'UEvideo' ($img + $vid)
  ueinter = Files 'UEIntreractives' ($img + $vid)
  neuro   = Files 'Neuro-video' ($img + $vid)
}
$json = ConvertTo-Json -InputObject $data -Compress -Depth 4

# Light copies of images: _thumbs (tiles, 1400 px) and _view (Static viewer, 2560 px). Originals are not changed.
Add-Type -AssemblyName System.Drawing
$jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$script:made = 0
$script:skipped = 0
function Save-Resized($srcPath, $dstPath, $maxSide, $quality) {
  $pic = [System.Drawing.Image]::FromFile($srcPath)
  try {
    $scale = [Math]::Min(1.0, $maxSide / [Math]::Max($pic.Width, $pic.Height))
    $ext = [System.IO.Path]::GetExtension($srcPath).ToLower()
    if ($scale -ge 1.0 -and ($ext -eq '.jpg' -or $ext -eq '.jpeg')) {
      Copy-Item -LiteralPath $srcPath -Destination $dstPath -Force
      return
    }
    $nw = [int][Math]::Max(1, [Math]::Round($pic.Width * $scale))
    $nh = [int][Math]::Max(1, [Math]::Round($pic.Height * $scale))
    $bmp = New-Object System.Drawing.Bitmap($nw, $nh)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.Clear([System.Drawing.Color]::Black)
    $g.DrawImage($pic, 0, 0, $nw, $nh)
    $g.Dispose()
    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$quality)
    $bmp.Save($dstPath, $jpegCodec, $ep)
    $bmp.Dispose()
  } finally { $pic.Dispose() }
}
function Make-Derived($sub, $withView) {
  $d = Join-Path $c $sub
  if (-not (Test-Path -LiteralPath $d)) { return }
  $files = Get-ChildItem -LiteralPath $d -File | Where-Object { @('.jpg','.jpeg','.png') -contains $_.Extension.ToLower() }
  foreach ($f in $files) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    $targets = @(@{ dir = '_thumbs'; max = 1400; q = 82 })
    if ($withView) { $targets += @{ dir = '_view'; max = 2560; q = 88 } }
    foreach ($t in $targets) {
      $td = Join-Path $d $t.dir
      if (-not (Test-Path -LiteralPath $td)) { New-Item -ItemType Directory -Path $td | Out-Null }
      $dst = Join-Path $td ($base + '.jpg')
      if ((Test-Path -LiteralPath $dst) -and ((Get-Item -LiteralPath $dst).LastWriteTime -ge $f.LastWriteTime)) { $script:skipped++; continue }
      try { Save-Resized $f.FullName $dst $t.max $t.q; $script:made++ }
      catch { Write-Host "Skipped $($f.Name): $($_.Exception.Message)" }
    }
  }
}
Write-Host "Preparing light image copies (the first run can take a while)..."
Make-Derived 'Static' $true
Make-Derived 'Video' $false
Make-Derived 'UEvideo' $false
Make-Derived 'UEIntreractives' $false
Make-Derived 'Neuro-video' $false
Write-Host "Images: created $($script:made), already up to date $($script:skipped)"

# site.json (texts) is validated and embedded so the site also works when opened from disk
$extra = ''
$siteFile = Join-Path $root 'site.json'
if (Test-Path -LiteralPath $siteFile) {
  $raw = (Get-Content -LiteralPath $siteFile -Raw -Encoding UTF8).Trim()
  try {
    $null = $raw | ConvertFrom-Json -ErrorAction Stop
    $extra = "window.SITE_DATA = $raw;`n"
    Write-Host "site.json: OK"
  } catch {
    Write-Host "ERROR: site.json is not valid JSON, texts were NOT updated."
    Write-Host "Check commas, quotes and brackets near the place below:"
    Write-Host $_.Exception.Message
  }
} else {
  Write-Host "site.json not found next to index.html"
}

$out = Join-Path $c 'manifest.js'
[System.IO.File]::WriteAllText($out, "window.CONTENT = $json;`n$extra", (New-Object System.Text.UTF8Encoding $false))
Write-Host "Done: $out"
Write-Host "Static files: $($data.static.Count)"
Write-Host "Video files: $($data.video.Count)"
Write-Host "UE video files: $($data.uevideo.Count)"
Write-Host "UE interactives: $($data.ueinter.Count)"
Write-Host "Neuro video: $($data.neuro.Count)"
