# Regenerates the coloured status dots used as row icons.
# Run once while developing; the PNGs are shipped with the plugin so the plugin itself has no build step.
#
# EdgeDock draws a row's icon at 16 px inside Ui.Img(24); a 22 px antialiased disc in a thin colour on a
# dark panel is almost invisible, so the dots are solid, fully saturated, ringed in white and drawn at
# 32 px so the downscale keeps the edge.
Add-Type -AssemblyName System.Drawing
$dir = Join-Path $PSScriptRoot 'icons'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$colors = @{
    green  = '#39D353'   # online
    lgreen = '#9BFF4D'   # in game
    yellow = '#FFC93C'   # away / snooze
    red    = '#FF4D4D'   # do not disturb
    gray   = '#9AA0A6'   # offline
    purple = '#B388FF'   # private
    blue   = '#4DA6FF'   # playing on this PC
}
foreach ($k in $colors.Keys) {
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $c = [System.Drawing.ColorTranslator]::FromHtml($colors[$k])
    # white ring, then the colour: the ring keeps the dot readable on both light and dark panels
    $ring = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $g.FillEllipse($ring, 2, 2, 28, 28)
    $ring.Dispose()
    $b = New-Object System.Drawing.SolidBrush $c
    $g.FillEllipse($b, 5, 5, 22, 22)
    $b.Dispose(); $g.Dispose()
    $bmp.Save((Join-Path $dir "$k.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}
"icons: $($colors.Count)"
