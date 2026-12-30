# Regenerates the coloured status dots used as row icons.
# Run once while developing; the PNGs are shipped with the plugin so the plugin itself has no build step.
#
# EdgeDock draws a row's icon at 16 px inside Ui.Img(24); a 22 px antialiased disc in a thin colour on a
# dark panel is almost invisible, so the dots are solid, fully saturated and drawn at 64 px so the
# downscale to 16 px keeps a clean edge. No ring: the colour itself is the signal on both themes, and a
# ring made the dot look larger and added a grey outline on light panels.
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
    $bmp = New-Object System.Drawing.Bitmap 64, 64
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $c = [System.Drawing.ColorTranslator]::FromHtml($colors[$k])
    $b = New-Object System.Drawing.SolidBrush $c
    $g.FillEllipse($b, 10, 10, 44, 44)
    $b.Dispose(); $g.Dispose()
    $bmp.Save((Join-Path $dir "$k.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}
"icons: $($colors.Count)"
