# Gera o ícone da gota de água para Android, iOS, macOS e Web.
#
# Uso (na raiz do repositório):
#   powershell -ExecutionPolicy Bypass -File .\scripts\gerar_icones.ps1
#
# O desenho é feito com System.Drawing, por isso não é preciso nenhuma
# dependência extra (nem flutter_launcher_icons). O PNG mestre fica em
# assets/icon/app_icon.png e pode ser usado para regenerar os ícones.
Add-Type -AssemblyName System.Drawing

$repo = Split-Path -Parent $PSScriptRoot
if (-not $repo) { $repo = (Get-Location).Path }

function New-Ponto([float]$x, [float]$y) {
  return (New-Object System.Drawing.PointF($x, $y))
}

function New-IconeGota {
  param(
    [int]$size,
    [string]$caminho,
    [bool]$arredondado,
    [double]$escala = 1.0,
    [bool]$comAlfa = $true
  )

  $pasta = Split-Path -Parent $caminho
  if (-not (Test-Path -LiteralPath $pasta)) {
    New-Item -ItemType Directory -Path $pasta -Force | Out-Null
  }

  # iOS/macOS exigem ícones sem canal de transparência.
  $formato = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
  if (-not $comAlfa) {
    $formato = [System.Drawing.Imaging.PixelFormat]::Format24bppRgb
  }
  $bmp = New-Object System.Drawing.Bitmap($size, $size, $formato)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality

  $rect = New-Object System.Drawing.RectangleF(0, 0, $size, $size)

  # Fundo com cantos arredondados (Android/web) ou quadrado (iOS/macOS, que
  # aplicam a máscara do sistema).
  if ($arredondado) {
    $raio = [float]($size * 0.22)
    $diametro = $raio * 2
    $fundo = New-Object System.Drawing.Drawing2D.GraphicsPath
    $fundo.AddArc(0, 0, $diametro, $diametro, 180, 90)
    $fundo.AddArc(($size - $diametro), 0, $diametro, $diametro, 270, 90)
    $fundo.AddArc(($size - $diametro), ($size - $diametro), $diametro, $diametro, 0, 90)
    $fundo.AddArc(0, ($size - $diametro), $diametro, $diametro, 90, 90)
    $fundo.CloseFigure()
    $g.SetClip($fundo)
  }

  $azulEscuro = [System.Drawing.Color]::FromArgb(255, 7, 82, 168)
  $azulClaro = [System.Drawing.Color]::FromArgb(255, 36, 170, 255)
  $gradiente = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $azulEscuro, $azulClaro, 45.0)
  $g.FillRectangle($gradiente, $rect)

  # Gota de água branca, centrada e proporcional ao tamanho do ícone.
  $deslocamento = [double](1.0 - $escala) / 2.0
  $px = { param([double]$x) [float](($x * $escala + $deslocamento) * $size) }
  $py = { param([double]$y) [float](($y * $escala + $deslocamento) * $size) }

  $gota = New-Object System.Drawing.Drawing2D.GraphicsPath
  $gota.StartFigure()
  $gota.AddBezier(
    (New-Ponto (& $px 0.5) (& $py 0.10)),
    (New-Ponto (& $px 0.31) (& $py 0.35)),
    (New-Ponto (& $px 0.165) (& $py 0.52)),
    (New-Ponto (& $px 0.165) (& $py 0.645))
  )
  $gota.AddBezier(
    (New-Ponto (& $px 0.165) (& $py 0.645)),
    (New-Ponto (& $px 0.165) (& $py 0.825)),
    (New-Ponto (& $px 0.315) (& $py 0.915)),
    (New-Ponto (& $px 0.5) (& $py 0.915))
  )
  $gota.AddBezier(
    (New-Ponto (& $px 0.5) (& $py 0.915)),
    (New-Ponto (& $px 0.685) (& $py 0.915)),
    (New-Ponto (& $px 0.835) (& $py 0.825)),
    (New-Ponto (& $px 0.835) (& $py 0.645))
  )
  $gota.AddBezier(
    (New-Ponto (& $px 0.835) (& $py 0.645)),
    (New-Ponto (& $px 0.835) (& $py 0.52)),
    (New-Ponto (& $px 0.69) (& $py 0.35)),
    (New-Ponto (& $px 0.5) (& $py 0.10))
  )
  $gota.CloseFigure()
  $g.FillPath([System.Drawing.Brushes]::White, $gota)

  # Brilho suave na gota.
  $brilho = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, 255, 255, 255))
  $g.FillEllipse(
    $brilho,
    (& $px 0.31),
    (& $py 0.56),
    [float]($size * 0.10 * $escala),
    [float]($size * 0.17 * $escala)
  )

  $bmp.Save($caminho, [System.Drawing.Imaging.ImageFormat]::Png)

  $brilho.Dispose()
  $gota.Dispose()
  $gradiente.Dispose()
  if ($fundo) { $fundo.Dispose() }
  $g.Dispose()
  $bmp.Dispose()
}
# Android: ícones legacy (48 a 192 px), com cantos arredondados.
$android = @(
  @{ Pasta = 'mipmap-mdpi'; Tamanho = 48 },
  @{ Pasta = 'mipmap-hdpi'; Tamanho = 72 },
  @{ Pasta = 'mipmap-xhdpi'; Tamanho = 96 },
  @{ Pasta = 'mipmap-xxhdpi'; Tamanho = 144 },
  @{ Pasta = 'mipmap-xxxhdpi'; Tamanho = 192 }
)
foreach ($item in $android) {
  $destino = Join-Path $repo ('android/app/src/main/res/' + $item.Pasta + '/ic_launcher.png')
  New-IconeGota -size $item.Tamanho -caminho $destino -arredondado $true
}
Write-Host 'Android: 5 ícones atualizados.'

# iOS: quadrados opacos (o iOS aplica a sua própria máscara).
$ios = @(
  @{ Nome = 'Icon-App-20x20@1x.png'; Tamanho = 20 },
  @{ Nome = 'Icon-App-20x20@2x.png'; Tamanho = 40 },
  @{ Nome = 'Icon-App-20x20@3x.png'; Tamanho = 60 },
  @{ Nome = 'Icon-App-29x29@1x.png'; Tamanho = 29 },
  @{ Nome = 'Icon-App-29x29@2x.png'; Tamanho = 58 },
  @{ Nome = 'Icon-App-29x29@3x.png'; Tamanho = 87 },
  @{ Nome = 'Icon-App-40x40@1x.png'; Tamanho = 40 },
  @{ Nome = 'Icon-App-40x40@2x.png'; Tamanho = 80 },
  @{ Nome = 'Icon-App-40x40@3x.png'; Tamanho = 120 },
  @{ Nome = 'Icon-App-60x60@2x.png'; Tamanho = 120 },
  @{ Nome = 'Icon-App-60x60@3x.png'; Tamanho = 180 },
  @{ Nome = 'Icon-App-76x76@1x.png'; Tamanho = 76 },
  @{ Nome = 'Icon-App-76x76@2x.png'; Tamanho = 152 },
  @{ Nome = 'Icon-App-83.5x83.5@2x.png'; Tamanho = 167 },
  @{ Nome = 'Icon-App-1024x1024@1x.png'; Tamanho = 1024 }
)
$pastaIOS = Join-Path $repo 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
foreach ($item in $ios) {
  New-IconeGota -size $item.Tamanho -caminho (Join-Path $pastaIOS $item.Nome) -arredondado $false -comAlfa $false
}
Write-Host 'iOS: 15 ícones atualizados.'

# macOS: quadrados opacos.
$mac = @(
  @{ Nome = 'app_icon_16.png'; Tamanho = 16 },
  @{ Nome = 'app_icon_32.png'; Tamanho = 32 },
  @{ Nome = 'app_icon_64.png'; Tamanho = 64 },
  @{ Nome = 'app_icon_128.png'; Tamanho = 128 },
  @{ Nome = 'app_icon_256.png'; Tamanho = 256 },
  @{ Nome = 'app_icon_512.png'; Tamanho = 512 },
  @{ Nome = 'app_icon_1024.png'; Tamanho = 1024 }
)
$pastaMac = Join-Path $repo 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
foreach ($item in $mac) {
  New-IconeGota -size $item.Tamanho -caminho (Join-Path $pastaMac $item.Nome) -arredondado $false -comAlfa $false
}
Write-Host 'macOS: 7 ícones atualizados.'

# Web: favicon e ícones PWA.
New-IconeGota -size 32 -caminho (Join-Path $repo 'web/favicon.png') -arredondado $true
New-IconeGota -size 192 -caminho (Join-Path $repo 'web/icons/Icon-192.png') -arredondado $true
New-IconeGota -size 512 -caminho (Join-Path $repo 'web/icons/Icon-512.png') -arredondado $true
New-IconeGota -size 192 -caminho (Join-Path $repo 'web/icons/Icon-maskable-192.png') -arredondado $true -escala 0.86
New-IconeGota -size 512 -caminho (Join-Path $repo 'web/icons/Icon-maskable-512.png') -arredondado $true -escala 0.86
Write-Host 'Web: favicon e ícones PWA atualizados.'

# PNG mestre para regenerar no futuro.
New-IconeGota -size 1024 -caminho (Join-Path $repo 'assets/icon/app_icon.png') -arredondado $false -comAlfa $false
Write-Host 'PNG mestre: assets/icon/app_icon.png'

