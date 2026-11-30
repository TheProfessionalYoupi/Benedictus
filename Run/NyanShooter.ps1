<#
.SYNOPSIS
    NYAN SHOOTER - mini-jeu 2D en PowerShell / Windows Forms.

.DESCRIPTION
    Un nyan-cat en bas de l'écran, un décor qui défile verticalement, des vaisseaux
    ennemis à détruire au laser. Survis jusqu'à la fin du chrono pour gagner,
    perds toutes tes vies et c'est le Game Over.

    Commandes : ← → ou Q / D = déplacer | Espace = tirer | pause = $KEY_PAUSE (réglable)
                B = pouvoir 1 (rayon des deux côtés) | V = pouvoir 2 (rayon large vers le haut)
                Entrée = jouer / rejouer | Échap = abandonner la partie

    Bonus : de temps en temps, un objet défile avec le décor. Il faut le TOUCHER avec le chat
    (les tirs et les rayons passent à travers) :
      cœur = +1 vie (même au-dessus du maximum) | biberon = tir plus fort et plus large (niveaux)
      bouclier = invincible quelques secondes, et blesse les ennemis au contact | étoile rose (ultra-rare) = détruit tous les ennemis

    Les réglages (vies, durée, taille de la fenêtre, fichiers MP3) sont juste en dessous.
    La fenêtre occupe une part fixe de l'écran, quelles que soient la résolution et
    l'échelle d'affichage Windows (100 %, 125 %, 150 %...).

    Lancement : powershell -STA -ExecutionPolicy Bypass -File .\NyanShooter.ps1
    (enregistrer le fichier en UTF-8 avec BOM pour les accents sous PowerShell 5.1)
#>

#region ===== PARAMÈTRES À MODIFIER =====
$GAME_LIVES    = 3       # nombre de vies au départ
$GAME_DURATION = 180      # temps à survivre, en secondes
# Difficulté, en % : 100 = normale, 50 = moitié moins d'ennemis, 200 = deux fois plus.
# Elle règle le nombre d'ennemis qui apparaissent et leur régularité (fréquence d'apparition).
# La difficulté glisse progressivement de DÉBUT à FIN sur toute la durée de la partie.
$DIFFICULTY_START = 50     # difficulté au début de la partie (%)
$DIFFICULTY_END   = 200    # difficulté à la fin de la partie (%)
# Taille de la fenêtre : 1.0 = le plus petit côté de l'écran (la hauteur sur un écran 16:9).
# Deux ratios égaux donnent donc une fenêtre CARRÉE. La fenêtre ne dépasse jamais de l'écran.
$SCREEN_RATIO_H = 1.30   # largeur de la fenêtre
$SCREEN_RATIO_V = 0.75   # hauteur de la fenêtre

$KEY_PAUSE = 'P'         # touche de pause (nom .NET d'une touche : P, Space, Tab, F1, Pause...)
$BEAM_SQUIRT  = 'Double gicle' # nom du pouvoir 1 (affiché dans le HUD et le menu)
$KEY_BEAM  = 'B'         # touche du pouvoir 1 : rayon des deux côtés (utilisable quand la jauge 1 est pleine)
$BEAM_DURATION    = 1.0   # durée du pouvoir 1, en secondes
$BEAM_SCORE_COST  = 1000  # points de score à engranger pour remplir la jauge 1
$BEAM_PRISM       = 'Rayon prisme' # nom du pouvoir 2 (affiché dans le HUD et le menu)
$KEY_BEAM2        = 'V'   # touche du pouvoir 2 : rayon large et bref, vers le haut
$BEAM2_DURATION   = 0.5   # durée du pouvoir 2, en secondes
$BEAM2_SCORE_COST = 2000  # points de score à engranger pour remplir la jauge 2 (indépendante de la 1)

# Bonus : objets qui défilent avec le décor. Le nyan-cat doit les toucher (les tirs et les rayons les ignorent).
$BONUS_INTERVAL_MIN = 15     # délai minimum entre deux apparitions de bonus (s)
$BONUS_INTERVAL_MAX = 45     # délai maximum (s) ; le délai réel est tiré au hasard entre les deux
# Poids de tirage de chaque bonus (probabilité relative ; 0 = ce bonus n'apparaît jamais)
$BONUS_W_HEART  = 20         # cœur : +1 vie (s'ajoute même si toutes les vies sont déjà là)
$BONUS_W_MILK   = 20         # biberon de lait : +1 niveau de tir normal
$BONUS_W_SHIELD = 30         # bouclier : invincibilité temporaire
$BONUS_W_STAR   = 7          # étoile rose : détruit tous les ennemis présents (ultra-rare)
$SHIELD_DURATION   = 10.0    # durée du bouclier, en secondes
$STAR_CLEARS_SHOTS = $true   # l'étoile efface aussi les missiles et les tirs ennemis (pas seulement les vaisseaux)
$MILK_LOSE_ON_HIT  = $false  # $true : on perd un niveau de tir à chaque fois qu'on est touché
# Niveaux du tir normal : le 1er est le tir de départ, chaque biberon passe au suivant (niveau max = dernier).
# Dmg = points de vie retirés à l'ennemi touché, Half = demi-largeur du tir (en px).
$LASER_LEVELS = @(
    @{ Dmg = 1; Half = 2 },
    @{ Dmg = 2; Half = 4 },
    @{ Dmg = 2; Half = 6 },
    @{ Dmg = 3; Half = 8 }
)

# Effets sonores : un fichier MP3 par événement.
$RDIR = "$PSScriptRoot\..\Content\Ressources\"
$ODIR = "$PSScriptRoot\..\Content\"
$SOUNDS = @{
    Laser         = Join-Path $RDIR 'NyanLaser.mp3'     # tir du nyan-cat
    Boom          = Join-Path $RDIR 'TinyFart.mp3'      # destruction d'un vaisseau léger
    BigBoom       = Join-Path $RDIR 'MiddleFart.mp3'    # destruction d'un vaisseau lourd
    Hurt          = Join-Path $RDIR 'Ahh.mp3'           # le nyan-cat perd une vie
    Win           = Join-Path $ODIR 'HappySong.mp3'     # victoire
    Lose          = Join-Path $RDIR 'SpongeBobFail.mp3' # game over
    Missile       = Join-Path $RDIR 'TaGeule.mp3'       # lancement d'un missile à tête chercheuse
    EnemyShot     = Join-Path $RDIR 'Laser.mp3'         # tir d'un ennemi
    MoveLeft      = Join-Path $RDIR 'NyanMoves.mp3'     # le nyan-cat se met à aller vers la gauche
    MoveRight     = Join-Path $RDIR 'NyanMoves.mp3'     # le nyan-cat se met à aller vers la droite
    Beam          = Join-Path $RDIR 'NyanFxxk.mp3'      # pouvoir 1 (lateral)
    Beam2         = Join-Path $RDIR 'Nyah.mp3'          # pouvoir 2 (frontal)
    LauncherDeath = Join-Path $RDIR 'FartSquish.mp3'    # destruction du vaisseau lanceur de missiles
    MissileDeath  = Join-Path $RDIR 'Doh.mp3'           # destruction d'un missile à tête chercheuse
    # Bonus
    BonusHeart    = Join-Path $ODIR 'uwu.mp3'           # ramassage d'un cœur
    BonusMilk     = Join-Path $ODIR 'Pokeball.mp3'      # ramassage d'un biberon
    BonusShield   = Join-Path $ODIR 'Tuturu.mp3'        # ramassage d'un bouclier
    BonusStar     = Join-Path $ODIR 'Woah.mp3'          # ramassage de l'étoile rose
    # Musiques
    MusicMenu     = Join-Path $ODIR 'NyanCatSong.mp3'    # uniquement dans le menu
    MusicGame     = Join-Path $ODIR 'NyanSlowInstru.mp3' # uniquement pendant la partie
    MusicPause    = Join-Path $RDIR 'M-e-o-w.mp3'        # uniquement en pause
}
$SOUND_VOLUME = 0.7    # volume des effets sonores, de 0.0 à 1.0
$MUSIC_VOLUME = 0.35   # volume des musiques, de 0.0 à 1.0
#endregion

#region ===== Résolution et échelle d'affichage =====
Add-Type -AssemblyName System.Drawing

# Code C# compilé une seule fois :
#  - NyanDpi : le script se déclare "sensible au DPI" (Windows ne l'étire plus, donc plus de flou,
#    et les tailles d'écran lues sont en vrais pixels). À faire avant de créer une fenêtre.
#  - NyanGfx : primitives de dessin appelées des centaines de fois par image. Un appel de méthode
#    compilée est beaucoup plus léger qu'une fonction PowerShell, et les conversions en 'single'
#    (nécessaires pour éviter la surcharge entière de GDI+) se font ici une fois pour toutes.
if (-not ('NyanGfx' -as [type])) {
    # Sous Windows PowerShell 5.1 tout est dans System.Drawing.dll ; sous PowerShell 7 (.NET), PointF est dans un autre assembly
    $gfxRefs = @([System.Drawing.Graphics].Assembly.Location, [System.Drawing.PointF].Assembly.Location) | Select-Object -Unique
    Add-Type -ReferencedAssemblies $gfxRefs -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;

public static class NyanDpi
{
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

    public static void Enable()
    {
        try { if (SetProcessDpiAwarenessContext(new IntPtr(-4))) return; } catch (Exception) { }
        try { SetProcessDPIAware(); } catch (Exception) { }
    }
}

public static class NyanGfx
{
    public static void Rect(Graphics g, Brush b, double x, double y, double w, double h)
    {
        g.FillRectangle(b, (float)x, (float)y, (float)w, (float)h);
    }

    public static void Ell(Graphics g, Brush b, double x, double y, double w, double h)
    {
        g.FillEllipse(b, (float)x, (float)y, (float)w, (float)h);
    }

    // Polygone à partir d'une liste plate x1,y1,x2,y2,... ; fill et/ou outline peuvent être null
    public static void Poly(Graphics g, Brush fill, Pen outline, double[] xy)
    {
        PointF[] pts = new PointF[xy.Length / 2];
        for (int i = 0; i < pts.Length; i++)
            pts[i] = new PointF((float)xy[2 * i], (float)xy[2 * i + 1]);
        if (fill != null) g.FillPolygon(fill, pts);
        if (outline != null) g.DrawPolygon(outline, pts);
    }
}
'@
}
[NyanDpi]::Enable()

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName PresentationCore
[System.Windows.Forms.Application]::EnableVisualStyles()

# Taille de la fenêtre = ratio x le plus petit côté de l'écran (ratios égaux = fenêtre carrée)
$scr   = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$short = [math]::Min($scr.Width, $scr.Height)
$winW  = [int]($short * [math]::Max(0.2, [double]$SCREEN_RATIO_H))
$winH  = [int]($short * [math]::Max(0.2, [double]$SCREEN_RATIO_V))
$form = New-Object System.Windows.Forms.Form
$form.AutoScaleMode   = 'None'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox     = $false
# On règle la zone de jeu (client) à la taille voulue, puis on la réduit proportionnellement
# (pour garder le même format) si les bordures + la barre de titre dépassaient de l'écran.
$form.ClientSize = [System.Drawing.Size]::new($winW, $winH)
$extraW = $form.Width  - $form.ClientSize.Width
$extraH = $form.Height - $form.ClientSize.Height
$fit = [math]::Min(1.0, [math]::Min(([double]($scr.Width - $extraW) / $winW), ([double]($scr.Height - $extraH) / $winH)))
$form.ClientSize = [System.Drawing.Size]::new([int]($winW * $fit), [int]($winH * $fit))

# Repère logique du jeu : hauteur fixe de 720 unités, largeur déduite du format de la fenêtre.
# Tout est dessiné dans ce repère, puis agrandi (ScaleTransform) à la taille réelle de la fenêtre.
$CLIENT_W = $form.ClientSize.Width
$CLIENT_H = $form.ClientSize.Height
$SCR_H = 720.0
$SCALE = $CLIENT_H / $SCR_H
$SCR_W = $CLIENT_W / $SCALE
#endregion

#region ===== Configuration du jeu =====
$CFG = @{
    Duration     = [double][math]::Max(1, $GAME_DURATION)   # secondes à survivre
    Lives        = [int][math]::Max(1, $GAME_LIVES)         # nombre de vies
    PlayerSpeed  = [math]::Max(330.0, 0.7 * $SCR_W)         # px/s (adapté à la largeur du champ de jeu)
    FireCooldown = 0.17    # s entre deux tirs
    LaserSpeed   = 700.0   # px/s
    Scroll       = 130.0   # vitesse de défilement du décor (px/s)
    Invincible   = 1.6     # s d'invincibilité après un impact
    MissileSpeed = 200.0   # px/s
    MissileTurn  = 2.0     # rad/s : rotation max du missile (plus bas = plus facile à esquiver)
    MissileLife  = 6.5     # s avant que le missile s'autodétruise
    MissileLoseDist    = 250.0  # px : en dessous de cette distance, le missile peut perdre sa cible
    MissileLoseAngle   = 35.0   # degrés au-dessus de l'horizontale du joueur : en dessous de cet angle (missile arrivant par le côté), il perd sa cible
    MissileLoseDeflect = 20.0   # degrés : écart de trajectoire au décrochage, pour que le missile passe à côté (0 = tout droit)
    MissileShotW = 18.0         # demi-largeur de la zone où un laser touche un missile (plus large que son dessin)
    MissileShotH = 24.0         # demi-hauteur de cette zone
    LauncherHP   = 4            # PV du lanceur de missiles
    BeamDuration  = [double]$BEAM_DURATION
    BeamCost      = 100.0                    # jauge de pouvoir (0 à 100) nécessaire pour tirer un pouvoir (commun aux deux)
    BeamHalfH     = 22.0                     # demi-épaisseur du rayon 1 (zone qui détruit)
    PowerPerPoint = 100.0 / [math]::Max(1.0, [double]$BEAM_SCORE_COST)    # % de jauge 1 gagnés par point de score
    Beam2Duration  = [double]$BEAM2_DURATION
    Beam2Half      = 70.0                    # demi-largeur du rayon large (px) : il fait donc 140 px de large
    ShieldDuration = [double][math]::Max(0.1, [double]$SHIELD_DURATION)   # durée du bouclier (s)
    MaxLevel       = [int]($LASER_LEVELS.Count - 1)                       # niveau de tir maximal (0 = tir de départ)
    Power2PerPoint = 100.0 / [math]::Max(1.0, [double]$BEAM2_SCORE_COST)  # % de jauge 2 gagnés par point de score
}
$PW = 46    # largeur de la hitbox du joueur
$PH = 30    # hauteur de la hitbox du joueur
$DIFF_START = [int][math]::Min(1000, [math]::Max(10, $DIFFICULTY_START))
$DIFF_END   = [int][math]::Min(1000, [math]::Max(10, $DIFFICULTY_END))
$DENSITY = [math]::Max(1.0, $SCR_W / 480.0)   # champ plus large => plus d'étoiles et d'ennemis
$rng = New-Object System.Random

# Effets d'une destruction d'ennemi, par type (0 = éclaireur, 1 = lourd, 2 = lanceur de missiles)
$ENEMY_FX = @(
    @{ Score = 100; Particles = 16; Scale = 0.9; Sound = 'Boom' },
    @{ Score = 300; Particles = 26; Scale = 1.2; Sound = 'BigBoom' },
    @{ Score = 500; Particles = 34; Scale = 1.4; Sound = 'LauncherDeath' }
)
#endregion

#region ===== Ressources GDI+ (créées une seule fois) =====
function New-SolidBrush([string]$Hex, [int]$Alpha = 255) {
    $c = [System.Drawing.ColorTranslator]::FromHtml($Hex)
    [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb($Alpha, $c))
}

$BR = @{
    White    = New-SolidBrush '#FFFFFF'
    Black    = New-SolidBrush '#000000'
    Gray     = New-SolidBrush '#9A9A9A'
    Tan      = New-SolidBrush '#FFCC99'
    Pink     = New-SolidBrush '#FF99FF'
    PinkDk   = New-SolidBrush '#FF3399'
    Cheek    = New-SolidBrush '#FF9999'
    Green    = New-SolidBrush '#33DD66'
    Purple   = New-SolidBrush '#A03CDC'
    Maroon   = New-SolidBrush '#B02A5C'
    Cyan     = New-SolidBrush '#66F0FF'
    Red      = New-SolidBrush '#FF3030'
    Orange   = New-SolidBrush '#FF9A1F'
    Yellow   = New-SolidBrush '#FFE066'
    DarkRed  = New-SolidBrush '#CC2200'
    Bullet   = New-SolidBrush '#FF4466'
    HeartOn  = New-SolidBrush '#FF3366'
    HeartOff = New-SolidBrush '#40405A'
    Dim      = New-SolidBrush '#000000' 150
    Star0    = New-SolidBrush '#6670A0'
    Star1    = New-SolidBrush '#B0B8E0'
    Star2    = New-SolidBrush '#FFFFFF'
    Halo     = New-SolidBrush '#FFFFFF' 55       # halo derrière les bonus
    Glass    = New-SolidBrush '#9FE8FF'          # verre du biberon
    ShieldBl = New-SolidBrush '#3399FF'          # bouclier (bonus)
    ShieldFill = New-SolidBrush '#66F0FF' 60     # bulle du bouclier autour du chat
    Flash    = New-SolidBrush '#FF99FF' 85       # flash rose de l'étoile
}
$RB     = @('#FF0000', '#FF9900', '#FFFF00', '#33FF00', '#0099FF', '#6633FF') | ForEach-Object { New-SolidBrush $_ }
$STAR_B = @($BR.Star0, $BR.Star1, $BR.Star2)
$STAR_K = @(0.25, 0.5, 0.9)   # facteur de parallaxe par couche
$PLB    = @((New-SolidBrush '#7A5CFF' 110), (New-SolidBrush '#FF6FB5' 100), (New-SolidBrush '#4FD1C5' 100))

$PEN_BLACK = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 2)
$PEN_SHIELD = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(200, 120, 240, 255), 3)
$FT = @{
    Title  = [System.Drawing.Font]::new('Segoe UI', 46, [System.Drawing.FontStyle]::Bold,    [System.Drawing.GraphicsUnit]::Pixel)
    Normal = [System.Drawing.Font]::new('Segoe UI', 16, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    Hud    = [System.Drawing.Font]::new('Segoe UI', 17, [System.Drawing.FontStyle]::Bold,    [System.Drawing.GraphicsUnit]::Pixel)
    Small  = [System.Drawing.Font]::new('Segoe UI', 14, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
}
$SF_C = [System.Drawing.StringFormat]::new(); $SF_C.Alignment = 'Center'; $SF_C.LineAlignment = 'Near'; $SF_C.FormatFlags = [System.Drawing.StringFormatFlags]::NoClip
$SF_R = [System.Drawing.StringFormat]::new(); $SF_R.Alignment = 'Far';    $SF_R.LineAlignment = 'Near'; $SF_R.FormatFlags = [System.Drawing.StringFormatFlags]::NoClip

$GRAD = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    [System.Drawing.RectangleF]::new(0, 0, $SCR_W, $SCR_H),
    [System.Drawing.Color]::FromArgb(8, 10, 40),
    [System.Drawing.Color]::FromArgb(48, 14, 80),
    [single]90)

# Positions des taches du pop-tart (constantes : ne pas les recréer à chaque image)
$NYAN_SPOTS = @(@(-18, -9), @(-8, -4), @(-16, 4), @(-2, 8), @(2, -9), @(-10, 10), @(4, 1))
#endregion

#region ===== Effets sonores (fichiers MP3) =====
$SND = @{ Pools = @{}; Idx = @{} }
# Nombre de lecteurs par son : ils sont utilisés à tour de rôle pour que les sons puissent se chevaucher
$SND_POOL = @{ Laser = 3; Boom = 3; BigBoom = 2; Hurt = 1; Win = 1; Lose = 1; Missile = 2; EnemyShot = 3; MoveLeft = 2; MoveRight = 2; Beam = 1; Beam2 = 1; LauncherDeath = 2; MissileDeath = 3 }

# Les musiques repartent au début quand elles se terminent (lecture en boucle)
$ON_MUSIC_ENDED = { param($sender, $ev) try { $sender.Position = [TimeSpan]::Zero; $sender.Play() } catch { } }

# Sons de déplacement : bouclent tant que le chat continue d'aller dans leur direction.
# (le test évite qu'une fin de lecture "en retard" relance le son après l'arrêt du mouvement)
$ON_MOVE_ENDED = {
    param($sender, $ev)
    try {
        if ($S.Mode -eq 'Playing') {
            $d = $S.Player.Dir
            if (($d -lt 0 -and ($SND.Pools['MoveLeft'] -contains $sender)) -or ($d -gt 0 -and ($SND.Pools['MoveRight'] -contains $sender))) {
                $sender.Position = [TimeSpan]::Zero
                $sender.Play()
            }
        }
    } catch { }
}

foreach ($sname in @($SOUNDS.Keys)) {
    $spath = [string]$SOUNDS[$sname]
    if ([string]::IsNullOrWhiteSpace($spath)) { continue }
    if (-not [System.IO.Path]::IsPathRooted($spath) -and $PSScriptRoot) { $spath = Join-Path $PSScriptRoot $spath }
    if (-not (Test-Path -LiteralPath $spath -PathType Leaf)) { Write-Warning "Son introuvable ($sname) : $spath"; continue }
    try {
        $suri    = [System.Uri]::new([System.IO.Path]::GetFullPath($spath))
        $isMusic = $sname -like 'Music*'
        $isMove  = $sname -like 'Move*'
        $svol    = if ($isMusic) { $MUSIC_VOLUME } else { $SOUND_VOLUME }
        $svol    = [math]::Min(1.0, [math]::Max(0.0, [double]$svol))
        $scount  = if ($SND_POOL.ContainsKey($sname)) { $SND_POOL[$sname] } else { 1 }
        $spool = @(for ($i = 0; $i -lt $scount; $i++) {
            $mp = New-Object System.Windows.Media.MediaPlayer
            $mp.Volume = $svol
            if ($isMusic) { $mp.add_MediaEnded($ON_MUSIC_ENDED) }
            if ($isMove)  { $mp.add_MediaEnded($ON_MOVE_ENDED) }
            $mp.Open($suri)
            $mp
        })
        $SND.Pools[$sname] = $spool
        $SND.Idx[$sname]   = 0
    } catch { Write-Warning "Son non chargé ($sname) : $_" }
}

function Play-Sound([string]$Name) {
    $pool = $SND.Pools[$Name]
    if (-not $pool) { return }
    try {
        $k = $SND.Idx[$Name]
        $SND.Idx[$Name] = ($k + 1) % $pool.Count
        $mp = $pool[$k]
        $mp.Stop()
        $mp.Position = [TimeSpan]::Zero
        $mp.Play()
    } catch { }
}

# Pistes à lecteur unique (musiques, sons des pouvoirs) : Start | Resume | Pause | Stop
function Invoke-Track([string]$Name, [string]$Action) {
    $pool = $SND.Pools[$Name]
    if (-not $pool) { return }
    try {
        $mp = $pool[0]
        switch ($Action) {
            'Start'  { $mp.Stop(); $mp.Position = [TimeSpan]::Zero; $mp.Play() }
            'Resume' { $mp.Play() }
            'Pause'  { $mp.Pause() }
            'Stop'   { $mp.Stop() }
        }
    } catch { }
}

# Coupe immédiatement les sons de déplacement (ils ne doivent jamais durer plus que le mouvement)
function Stop-MoveSounds {
    foreach ($mname in @('MoveLeft', 'MoveRight')) {
        $mpool = $SND.Pools[$mname]
        if ($mpool) { foreach ($mp in $mpool) { try { $mp.Stop() } catch { } } }
    }
}

# Menu -> musique de menu | Partie -> musique de jeu | Pause -> musique de pause
# (la musique de jeu est mise en pause puis reprise là où elle en était) | Victoire / défaite -> silence
function Update-Music {
    $mode = if ($S.Mode -eq 'Confirm') { 'Paused' } else { $S.Mode }   # la confirmation d'abandon se comporte comme la pause
    $prev = $S.MusicMode
    if ($mode -eq $prev) { return }
    $S.MusicMode = $mode
    switch ($prev) {
        'Menu'    { Invoke-Track 'MusicMenu' 'Stop' }
        'Playing' { if ($mode -eq 'Paused') { Invoke-Track 'MusicGame' 'Pause' } else { Invoke-Track 'MusicGame' 'Stop' } }
        'Paused'  { Invoke-Track 'MusicPause' 'Stop'; if ($mode -ne 'Playing') { Invoke-Track 'MusicGame' 'Stop' } }
    }
    switch ($mode) {
        'Menu'    { Invoke-Track 'MusicMenu' 'Start' }
        'Playing' { if ($prev -eq 'Paused') { Invoke-Track 'MusicGame' 'Resume' } else { Invoke-Track 'MusicGame' 'Start' } }
        'Paused'  { Invoke-Track 'MusicPause' 'Start' }
    }
}
#endregion

#region ===== État du jeu =====
$S = @{
    Mode        = 'Menu'      # Menu | Playing | Paused | Confirm | Win | Lose
    ConfirmFrom = 'Playing'   # mode à retrouver si on annule l'abandon
    MusicMode   = ''
    Keys        = New-Object 'System.Collections.Generic.HashSet[string]'
    Last        = 0.0         # horodatage de la dernière image
    T           = 0.0         # temps d'animation (continue pendant le menu)
}
$S.Lasers    = New-Object 'System.Collections.Generic.List[hashtable]'
$S.Enemies   = New-Object 'System.Collections.Generic.List[hashtable]'
$S.EBullets  = New-Object 'System.Collections.Generic.List[hashtable]'
$S.Missiles  = New-Object 'System.Collections.Generic.List[hashtable]'
$S.Particles = New-Object 'System.Collections.Generic.List[hashtable]'
$S.Rings     = New-Object 'System.Collections.Generic.List[hashtable]'
$S.Bonuses   = New-Object 'System.Collections.Generic.List[hashtable]'   # objets bonus qui défilent
$S.Popups    = New-Object 'System.Collections.Generic.List[hashtable]'   # textes flottants (« +1 vie »...)
$S.Stars = @(for ($i = 0; $i -lt [int](110 * $DENSITY); $i++) {
    @{ X = $rng.NextDouble() * $SCR_W; Y = $rng.NextDouble() * $SCR_H; L = $rng.Next(0, 3) }
})
$S.Planets = @(for ($i = 0; $i -lt [int][math]::Ceiling(3 * $DENSITY); $i++) {
    @{ X = $rng.NextDouble() * $SCR_W; Y = $rng.NextDouble() * $SCR_H; R = 28 + $rng.NextDouble() * 40; C = $i % 3 }
})

# Difficulté courante (1.0 = 100 %), interpolée linéairement sur la durée de la partie
function Get-Difficulty {
    $prog = [math]::Min(1.0, $S.Elapsed / $CFG.Duration)
    return ($DIFF_START + ($DIFF_END - $DIFF_START) * $prog) / 100.0
}

# Délai (s) avant la prochaine apparition d'un bonus : tiré au hasard entre MIN et MAX
function Get-BonusDelay {
    return $BONUS_INTERVAL_MIN + $rng.NextDouble() * [math]::Max(0.0, $BONUS_INTERVAL_MAX - $BONUS_INTERVAL_MIN)
}

function Reset-Game {
    $S.Elapsed    = 0.0
    $S.Diff       = Get-Difficulty      # difficulté courante, recalculée une fois par image
    $S.Lives      = $CFG.Lives
    $S.Score      = 0
    $S.SpawnT     = 0.8
    $S.Invincible = 0.0
    $S.Shake      = 0.0
    # Pouvoir 1 (rayon des deux côtés) : jauge Power, durée restante Beam ; pouvoir 2 (rayon large) : Power2 / Beam2.
    # <nom>Request = touche pressée ; <nom>Paused = son suspendu ; <nom>On = rayon actif cette image.
    $S.Power  = 0.0; $S.Beam  = 0.0; $S.BeamRequest  = $false; $S.BeamPaused  = $false; $S.BeamOn  = $false
    $S.Power2 = 0.0; $S.Beam2 = 0.0; $S.Beam2Request = $false; $S.Beam2Paused = $false; $S.Beam2On = $false
    $S.BeamY = 0.0; $S.Beam2X = 0.0      # position des rayons (mise à jour à chaque image)
    $S.Player     = @{ X = $SCR_W / 2.0; Y = $SCR_H - 60.0; Cool = 0.0; Dir = 0 }
    $S.Lasers.Clear(); $S.Enemies.Clear(); $S.EBullets.Clear(); $S.Missiles.Clear()
    $S.Particles.Clear(); $S.Rings.Clear(); $S.Bonuses.Clear(); $S.Popups.Clear()
    # Bonus : Level = niveau de tir (0 = départ), Shield = secondes de bouclier restantes,
    # BonusT = délai avant le prochain bonus, StarFlash = durée restante du flash de l'étoile
    $S.Level = 0; $S.Shield = 0.0; $S.StarFlash = 0.0; $S.BonusT = Get-BonusDelay
}
Reset-Game
#endregion

#region ===== Logique =====
function Add-Explosion([double]$x, [double]$y, [int]$n, [double]$scale) {
    if ($S.Particles.Count -lt 400) {
        for ($k = 0; $k -lt $n; $k++) {
            $a = $rng.NextDouble() * 6.2832
            $v = (40 + $rng.NextDouble() * 220) * $scale
            $life = 0.35 + $rng.NextDouble() * 0.6
            $S.Particles.Add(@{
                X = $x; Y = $y
                VX = [math]::Cos($a) * $v; VY = [math]::Sin($a) * $v
                Life = $life; Max = $life; Size = 2 + $rng.NextDouble() * 5
            })
        }
    }
    $S.Rings.Add(@{ X = $x; Y = $y; R = 28 * $scale + 10; Life = 0.35; Max = 0.35 })
}

# Score : alimente les deux jauges de pouvoir (chacune a son propre coût), sauf pendant un rayon (pour éviter les enchaînements)
function Add-Score([int]$Points) {
    $S.Score += $Points
    if ($S.Beam -le 0 -and $S.Beam2 -le 0) {
        $S.Power  = [math]::Min(100.0, $S.Power  + $Points * $CFG.PowerPerPoint)
        $S.Power2 = [math]::Min(100.0, $S.Power2 + $Points * $CFG.Power2PerPoint)
    }
}

# Destruction d'un ennemi (par un laser ou par un rayon) : score, explosion et son dédiés à son type
function Destroy-Enemy($en) {
    $fx = $ENEMY_FX[$en.Type]
    Add-Score $fx.Score
    Add-Explosion $en.X $en.Y $fx.Particles $fx.Scale
    Play-Sound $fx.Sound
}

# Destruction d'un missile à tête chercheuse (laser ou rayon)
function Destroy-Missile($ms) {
    Add-Score 50
    Add-Explosion $ms.X $ms.Y 10 0.7
    Play-Sound 'MissileDeath'
}

# Sons des rayons : suspendus pendant la pause / l'écran d'abandon, coupés en fin de partie
function Update-BeamSounds {
    foreach ($bn in @('Beam', 'Beam2')) {     # nom du compteur d'état = nom du son ; drapeau de pause = nom + 'Paused'
        $pk = $bn + 'Paused'
        if ($S.Mode -eq 'Playing') {
            if ($S[$pk]) { $S[$pk] = $false; if ($S[$bn] -gt 0) { Invoke-Track $bn 'Resume' } }
        } elseif ($S[$bn] -gt 0) {
            if ($S.Mode -eq 'Paused' -or $S.Mode -eq 'Confirm') {
                if (-not $S[$pk]) { $S[$pk] = $true; Invoke-Track $bn 'Pause' }
            } else {
                $S[$bn] = 0.0; $S[$pk] = $false; Invoke-Track $bn 'Stop'
            }
        }
    }
}

# Fin de partie par défaite (plus de vie, ou abandon)
function Set-GameOver {
    $S.Mode = 'Lose'
    Add-Explosion $S.Player.X $S.Player.Y 60 1.6
    Play-Sound 'Lose'
}

# Abandon volontaire : équivaut à perdre la partie
function Abandon-Game {
    $S.Lives = 0
    Set-GameOver
}

function Hurt-Player {
    $pl = $S.Player
    $S.Lives = $S.Lives - 1
    $S.Invincible = $CFG.Invincible
    $S.Shake = 0.35
    if ($MILK_LOSE_ON_HIT -and $S.Level -gt 0) { $S.Level = $S.Level - 1 }
    Add-Explosion $pl.X $pl.Y 18 0.8
    if ($S.Lives -le 0) { Set-GameOver } else { Play-Sound 'Hurt' }
}

# Missile à tête chercheuse : fonce droit devant, puis braque vers le joueur à vitesse de rotation limitée
function Spawn-Missile([double]$x, [double]$y) {
    $S.Missiles.Add(@{
        X = $x; Y = $y; Ang = [math]::PI / 2
        Speed = $CFG.MissileSpeed * [math]::Min(1.4, 0.85 + 0.15 * $S.Diff)
        Life = $CFG.MissileLife; TrailT = 0.0; Lost = $false
    })
    Play-Sound 'Missile'
}

# Types : 0 = éclaireur (1 PV), 1 = lourd (3 PV), 2 = lanceur de missiles (rare, stationne en haut de l'écran)
function Spawn-Enemy([double]$YOff = 0) {
    $dif = $S.Diff
    $nl = 0
    foreach ($o in $S.Enemies) { if ($o.Type -eq 2) { $nl++ } }
    if ($YOff -eq 0 -and $nl -lt 2 -and $rng.NextDouble() -lt ([math]::Min(0.15, 0.03 + 0.06 * $dif))) {
        $type = 2; $ew = 56; $eh = 36; $hp = [int]$CFG.LauncherHP
        $vy = 140.0; $amp = 60 + $rng.NextDouble() * 60
    } elseif ($rng.NextDouble() -lt ([math]::Min(0.5, 0.1 + 0.15 * $dif))) {
        $type = 1; $ew = 50; $eh = 44; $hp = 3
        $vy = $CFG.Scroll + 25; $amp = 15 + $rng.NextDouble() * 30
    } else {
        $type = 0; $ew = 34; $eh = 34; $hp = 1
        $vy = $CFG.Scroll + 40 + $rng.NextDouble() * 70; $amp = 20 + $rng.NextDouble() * 50
    }
    $bx = $ew + $rng.NextDouble() * [math]::Max(0.0, $SCR_W - 2 * $ew)
    $S.Enemies.Add(@{
        Type = $type; X = $bx; BaseX = $bx; Y = (-$eh - $YOff); W = $ew; H = $eh; HP = $hp
        VY = $vy; Phase = $rng.NextDouble() * 6.28; Amp = $amp
        Freq = 1 + $rng.NextDouble() * 1.5; Flash = 0.0
        ShootT = 1.0 + $rng.NextDouble() * 2.5
        State = 0; HoverY = 70 + $rng.NextDouble() * 90; Hover = 9 + $rng.NextDouble() * 5
    })
}

function Update-Background([double]$dt) {
    $sc = $CFG.Scroll
    foreach ($st in $S.Stars) {
        $st.Y += $sc * $STAR_K[$st.L] * $dt
        if ($st.Y -gt $SCR_H) { $st.Y = -6.0; $st.X = $rng.NextDouble() * $SCR_W }
    }
    foreach ($pt in $S.Planets) {
        $pt.Y += $sc * 0.55 * $dt
        if (($pt.Y - $pt.R) -gt $SCR_H) {
            $pt.R = 28 + $rng.NextDouble() * 40
            $pt.Y = -$pt.R - $rng.NextDouble() * 250
            $pt.X = $rng.NextDouble() * $SCR_W
            $pt.C = $rng.Next(0, 3)
        }
    }
}

function Update-Effects([double]$dt) {
    for ($i = $S.Particles.Count - 1; $i -ge 0; $i--) {
        $pa = $S.Particles[$i]
        $pa.X += $pa.VX * $dt
        $pa.Y += ($pa.VY + 40) * $dt
        $pa.Life -= $dt
        if ($pa.Life -le 0) { $S.Particles.RemoveAt($i) }
    }
    for ($i = $S.Rings.Count - 1; $i -ge 0; $i--) {
        $S.Rings[$i].Life -= $dt
        if ($S.Rings[$i].Life -le 0) { $S.Rings.RemoveAt($i) }
    }
    if ($S.Invincible -gt 0) { $S.Invincible -= $dt }
    if ($S.Shake -gt 0)      { $S.Shake -= $dt }
    if ($S.StarFlash -gt 0)  { $S.StarFlash -= $dt }
    for ($i = $S.Popups.Count - 1; $i -ge 0; $i--) {
        $pp = $S.Popups[$i]
        $pp.Y -= 45 * $dt
        $pp.Life -= $dt
        if ($pp.Life -le 0) { $S.Popups.RemoveAt($i) }
    }
}

# Déplacement, sons de déplacement, tir et lasers du joueur
function Update-Player([double]$dt) {
    $pl = $S.Player

    $dir = 0
    if ($S.Keys.Contains('Left')  -or $S.Keys.Contains('Q')) { $dir -= 1 }
    if ($S.Keys.Contains('Right') -or $S.Keys.Contains('D')) { $dir += 1 }
    $oldX = $pl.X
    $pl.X = [math]::Max(20.0, [math]::Min($SCR_W - 40.0, $oldX + $dir * $CFG.PlayerSpeed * $dt))
    # son pendant le déplacement : relancé en boucle s'il est plus court, coupé dès que le mouvement s'arrête
    # (rien si le chat est bloqué contre un bord)
    $eff = [math]::Sign($pl.X - $oldX)
    if ($eff -ne $pl.Dir) {
        Stop-MoveSounds   # le son précédent s'arrête avec le mouvement (arrêt ou changement de sens)
        if ($eff -gt 0) { Play-Sound 'MoveRight' } elseif ($eff -lt 0) { Play-Sound 'MoveLeft' }
        $pl.Dir = $eff
    }

    $pl.Cool -= $dt
    if ($S.Keys.Contains('Space') -and $pl.Cool -le 0) {
        $pl.Cool = $CFG.FireCooldown
        $lv = $LASER_LEVELS[[math]::Min([int]$S.Level, $CFG.MaxLevel)]
        $S.Lasers.Add(@{ X = $pl.X + 21; Y = $pl.Y - 20; HW = [double]$lv.Half; Dmg = [int]$lv.Dmg })
        Play-Sound 'Laser'
    }
    for ($i = $S.Lasers.Count - 1; $i -ge 0; $i--) {
        $ls = $S.Lasers[$i]
        $ls.Y -= $CFG.LaserSpeed * $dt
        if ($ls.Y -lt -30) { $S.Lasers.RemoveAt($i) }
    }
}

# Un pouvoir se déclenche si la touche a été pressée et que sa jauge est pleine ; son rayon dure $Duration s.
# Renvoie $true si le rayon est actif pendant cette image (y compris l'image de son déclenchement).
# $Name = nom du compteur d'état ET du son ('Beam' / 'Beam2') ; $PowerKey = jauge associée.
function Step-Power([string]$Name, [string]$PowerKey, [double]$Duration, [double]$Shake, [double]$dt) {
    $request = $Name + 'Request'
    if ($S[$Name] -le 0 -and $S[$request] -and $S[$PowerKey] -ge $CFG.BeamCost) {
        $S[$PowerKey] = 0.0
        $S[$Name] = $Duration
        $S.Shake = [math]::Max($S.Shake, $Shake)
        Play-Sound $Name
    }
    $S[$request] = $false
    $on = $S[$Name] -gt 0
    if ($on) {
        $S[$Name] -= $dt
        if ($S[$Name] -le 0) { $S[$Name] = 0.0; Invoke-Track $Name 'Stop' }   # le son s'arrête avec le rayon
    }
    return $on
}

function Update-Powers([double]$dt) {
    $pl = $S.Player
    $S.BeamOn  = Step-Power 'Beam'  'Power'  $CFG.BeamDuration  0.25 $dt   # pouvoir 1 : rayon de chaque côté du chat
    $S.Beam2On = Step-Power 'Beam2' 'Power2' $CFG.Beam2Duration 0.3  $dt   # pouvoir 2 : rayon large vers le haut
    $S.BeamY  = $pl.Y
    $S.Beam2X = $pl.X + 8
}

# Un rayon touche-t-il un objet centré en ($x, $y) ? Rayon 1 : bande horizontale à la hauteur du chat ;
# rayon 2 : colonne verticale au-dessus du chat, jusqu'à $minY. Les demi-dimensions ($halfW, $halfH) sont celles de l'objet.
function Test-BeamHit([double]$x, [double]$y, [double]$halfW, [double]$halfH, [double]$minY) {
    if ($S.BeamOn -and [math]::Abs($y - $S.BeamY) -lt ($halfH + $CFG.BeamHalfH)) { return $true }
    return ($S.Beam2On -and $y -lt ($S.BeamY + 10) -and $y -gt $minY -and [math]::Abs($x - $S.Beam2X) -lt ($CFG.Beam2Half + $halfW))
}

# Apparition des ennemis (de plus en plus fréquente)
function Update-Spawner([double]$dt) {
    $S.SpawnT -= $dt
    if ($S.SpawnT -gt 0) { return }
    # Au-dessus de 100 % : apparitions plus fréquentes ET par petits groupes.
    # En dessous : simplement plus espacées. Le débit moyen reste proportionnel à la difficulté.
    $dif = $S.Diff
    if ($dif -ge 1) { $grp = [math]::Sqrt($dif); $ifac = 1.0 / $grp } else { $grp = 1.0; $ifac = 1.0 / $dif }
    $cnt = [int][math]::Floor($grp)
    if ($rng.NextDouble() -lt ($grp - $cnt)) { $cnt++ }
    for ($c = 0; $c -lt $cnt; $c++) { Spawn-Enemy ($c * 50.0) }
    $S.SpawnT = 0.9 * $ifac * (0.6 + 0.8 * $rng.NextDouble()) / [math]::Sqrt($DENSITY)
}

function Update-Enemies([double]$dt) {
    $pl = $S.Player
    $anyBeam = $S.BeamOn -or $S.Beam2On
    for ($i = $S.Enemies.Count - 1; $i -ge 0; $i--) {
        $en = $S.Enemies[$i]
        if ($en.Type -eq 2) {
            # lanceur : descend jusqu'à sa position de tir, y reste un moment, puis repart vers le bas
            if ($en.State -eq 0) { $en.Y += $en.VY * $dt; if ($en.Y -ge $en.HoverY) { $en.State = 1 } }
            elseif ($en.State -eq 1) { $en.Hover -= $dt; if ($en.Hover -le 0) { $en.State = 2 } }
            else { $en.Y += ($CFG.Scroll + 170) * $dt }
        } else {
            $en.Y += $en.VY * $dt
        }
        $en.Phase += $en.Freq * $dt
        $en.X = [math]::Max($en.W / 2.0, [math]::Min($SCR_W - $en.W / 2.0, $en.BaseX + [math]::Sin($en.Phase) * $en.Amp))
        if ($en.Flash -gt 0) { $en.Flash -= $dt }

        if ($en.Y -gt ($SCR_H + 40)) { $S.Enemies.RemoveAt($i); continue }

        # rayons spéciaux : tuent en un coup tout ennemi qu'ils traversent (quel que soit son type)
        if ($anyBeam -and (Test-BeamHit $en.X $en.Y ($en.W / 2.0) ($en.H / 2.0) (-$en.H / 2.0))) {
            Destroy-Enemy $en
            $S.Enemies.RemoveAt($i)
            continue
        }

        # tir ennemi
        if ($en.Type -eq 2) {
            if ($en.State -ge 1 -and $en.Y -lt ($SCR_H * 0.6)) {
                $en.ShootT -= $dt
                if ($en.ShootT -le 0) {
                    $en.ShootT = (2.6 + $rng.NextDouble() * 1.6) / [math]::Sqrt([math]::Max(0.5, $S.Diff))
                    Spawn-Missile $en.X ($en.Y + $en.H / 2.0)
                }
            }
        } elseif ($en.Y -gt 0 -and $en.Y -lt ($SCR_H * 0.55)) {
            $en.ShootT -= $dt
            if ($en.ShootT -le 0) {
                $en.ShootT = 1.8 + $rng.NextDouble() * 2.2
                $S.EBullets.Add(@{ X = $en.X; Y = $en.Y + $en.H / 2.0; VY = 250.0 + $rng.NextDouble() * 60 })
                Play-Sound 'EnemyShot'
            }
        }

        # lasers vs ennemi
        $dead = $false
        for ($j = $S.Lasers.Count - 1; $j -ge 0; $j--) {
            $ls = $S.Lasers[$j]
            if ([math]::Abs($ls.X - $en.X) -lt ($en.W / 2.0 + $ls.HW + 1) -and [math]::Abs($ls.Y - $en.Y) -lt ($en.H / 2.0 + 10)) {
                $S.Lasers.RemoveAt($j)
                $en.HP = $en.HP - $ls.Dmg
                $en.Flash = 0.08
                if ($en.HP -le 0) { $dead = $true; break }
            }
        }
        if ($dead) {
            Destroy-Enemy $en
            $S.Enemies.RemoveAt($i)
            continue
        }

        # bouclier actif : toucher un ennemi agit comme un tir normal (dégâts du niveau de tir courant),
        # au plus une touche par ennemi et par FireCooldown, pour ne pas le tuer en une image
        if ($en.ContactT -gt 0) { $en.ContactT -= $dt }
        if ($S.Shield -gt 0 -and $en.ContactT -le 0 -and
            [math]::Abs($pl.X - $en.X) -lt (($PW + $en.W) / 2.0) -and
            [math]::Abs($pl.Y - $en.Y) -lt (($PH + $en.H) / 2.0)) {
            $en.ContactT = $CFG.FireCooldown
            $en.HP = $en.HP - $LASER_LEVELS[[math]::Min([int]$S.Level, $CFG.MaxLevel)].Dmg
            $en.Flash = 0.08
            if ($en.HP -le 0) {
                Destroy-Enemy $en
                $S.Enemies.RemoveAt($i)
                continue
            }
        }

        # ennemi vs joueur (collision)
        if ($S.Invincible -le 0 -and $S.Shield -le 0 -and
            [math]::Abs($pl.X - $en.X) -lt (($PW + $en.W) / 2.0 - 4) -and
            [math]::Abs($pl.Y - $en.Y) -lt (($PH + $en.H) / 2.0 - 4)) {
            Add-Explosion $en.X $en.Y 16 0.9
            $S.Enemies.RemoveAt($i)
            Hurt-Player
            if ($S.Mode -ne 'Playing') { return }
        }
    }
}

function Update-Missiles([double]$dt) {
    $pl = $S.Player
    $anyBeam = $S.BeamOn -or $S.Beam2On
    for ($i = $S.Missiles.Count - 1; $i -ge 0; $i--) {
        $ms = $S.Missiles[$i]
        $ms.Life -= $dt
        if (-not $ms.Lost) {
            # Perte de cible : de près, si le missile arrive trop "par le côté" (angle faible au-dessus de
            # l'horizontale du joueur), le joueur ne peut plus l'esquiver (il ne se déplace qu'horizontalement).
            # Le missile décroche alors définitivement et file droit devant lui.
            $mdx = $pl.X - $ms.X
            $mdy = $pl.Y - $ms.Y
            $mdist = [math]::Sqrt($mdx * $mdx + $mdy * $mdy)
            $melev = [math]::Atan2($mdy, [math]::Abs($mdx)) * 180.0 / [math]::PI
            $want  = [math]::Atan2($mdy, $mdx)
            if ($mdist -lt $CFG.MissileLoseDist -and $melev -lt $CFG.MissileLoseAngle) {
                $ms.Lost = $true
                # petit écart de trajectoire, du côté où le missile est déjà un peu décalé (ou vers le haut
                # s'il visait pile le joueur) : même une arrivée parfaitement horizontale finit par le manquer
                $dev = $CFG.MissileLoseDeflect * [math]::PI / 180.0
                $moff = [math]::Sin($ms.Ang - $want)
                if ([math]::Abs($moff) -lt 0.05) {
                    $sgn = if ([math]::Sin($ms.Ang + $dev) -lt [math]::Sin($ms.Ang - $dev)) { 1 } else { -1 }
                } else {
                    $sgn = if ($moff -gt 0) { 1 } else { -1 }
                }
                $ms.Ang += $sgn * $dev
            } else {
                # sinon il braque vers le joueur, mais avec une rotation limitée : il peut être esquivé
                $dang = $want - $ms.Ang
                while ($dang -gt [math]::PI)        { $dang -= 2 * [math]::PI }
                while ($dang -lt (-1 * [math]::PI)) { $dang += 2 * [math]::PI }
                $maxTurn = $CFG.MissileTurn * $dt
                $ms.Ang += [math]::Max(-$maxTurn, [math]::Min($maxTurn, $dang))
            }
        }
        $ms.X += [math]::Cos($ms.Ang) * $ms.Speed * $dt
        $ms.Y += [math]::Sin($ms.Ang) * $ms.Speed * $dt

        # traînée
        $ms.TrailT -= $dt
        if ($ms.TrailT -le 0 -and $S.Particles.Count -lt 400) {
            $ms.TrailT = 0.04
            $S.Particles.Add(@{ X = $ms.X - [math]::Cos($ms.Ang) * 8; Y = $ms.Y - [math]::Sin($ms.Ang) * 8; VX = 0.0; VY = 0.0; Life = 0.35; Max = 0.35; Size = 4.0 })
        }

        # fin de vie ou sortie de l'écran
        if ($ms.Life -le 0 -or $ms.Y -gt ($SCR_H + 40) -or $ms.Y -lt -80 -or $ms.X -lt -60 -or $ms.X -gt ($SCR_W + 60)) {
            if ($ms.Life -le 0) { Add-Explosion $ms.X $ms.Y 8 0.6 }   # auto-destruction : explosion seulement, pas de son
            $S.Missiles.RemoveAt($i)
            continue
        }

        # rayons spéciaux : détruisent aussi les missiles qu'ils traversent
        if ($anyBeam -and (Test-BeamHit $ms.X $ms.Y 8 8 -20)) {
            Destroy-Missile $ms
            $S.Missiles.RemoveAt($i)
            continue
        }

        # abattu par un laser
        $shot = $false
        for ($j = $S.Lasers.Count - 1; $j -ge 0; $j--) {
            $ls = $S.Lasers[$j]
            if ([math]::Abs($ls.X - $ms.X) -lt ($CFG.MissileShotW + $ls.HW - 2) -and [math]::Abs($ls.Y - $ms.Y) -lt $CFG.MissileShotH) {
                $S.Lasers.RemoveAt($j)
                $shot = $true
                break
            }
        }
        if ($shot) {
            Destroy-Missile $ms
            $S.Missiles.RemoveAt($i)
            continue
        }

        # bouclier actif : un missile qui touche le chat est détruit, comme s'il était abattu
        if ($S.Shield -gt 0 -and
            [math]::Abs($pl.X - $ms.X) -lt (($PW / 2.0) + 5) -and
            [math]::Abs($pl.Y - $ms.Y) -lt (($PH / 2.0) + 5)) {
            Destroy-Missile $ms
            $S.Missiles.RemoveAt($i)
            continue
        }

        # impact sur le joueur
        if ($S.Invincible -le 0 -and $S.Shield -le 0 -and
            [math]::Abs($pl.X - $ms.X) -lt (($PW / 2.0) + 5) -and
            [math]::Abs($pl.Y - $ms.Y) -lt (($PH / 2.0) + 5)) {
            Add-Explosion $ms.X $ms.Y 14 0.8
            $S.Missiles.RemoveAt($i)
            Hurt-Player
            if ($S.Mode -ne 'Playing') { return }
        }
    }
}

function Update-EnemyBullets([double]$dt) {
    $pl = $S.Player
    $anyBeam = $S.BeamOn -or $S.Beam2On
    for ($i = $S.EBullets.Count - 1; $i -ge 0; $i--) {
        $eb = $S.EBullets[$i]
        $eb.Y += $eb.VY * $dt
        if ($eb.Y -gt ($SCR_H + 20)) { $S.EBullets.RemoveAt($i); continue }
        # les rayons effacent aussi les tirs ennemis
        if ($anyBeam -and (Test-BeamHit $eb.X $eb.Y 4 4 -1000000)) { $S.EBullets.RemoveAt($i); continue }
        if ($S.Invincible -le 0 -and $S.Shield -le 0 -and
            [math]::Abs($pl.X - $eb.X) -lt (($PW / 2.0) + 4) -and
            [math]::Abs($pl.Y - $eb.Y) -lt (($PH / 2.0) + 5)) {
            $S.EBullets.RemoveAt($i)
            Hurt-Player
            if ($S.Mode -ne 'Playing') { return }
        }
    }
}

# ----- Bonus -----
# Texte flottant (« +1 vie », « Bouclier »...) qui monte puis s'efface
function Add-Popup([double]$x, [double]$y, [string]$text, $brush) {
    $S.Popups.Add(@{ X = $x; Y = $y; Text = $text; Brush = $brush; Life = 1.1; Max = 1.1 })
}

# Fait apparaître un bonus en haut de l'écran (tirage pondéré ; pas de biberon si le tir est déjà au maximum)
function Spawn-Bonus {
    $kinds = @('Heart', 'Milk', 'Shield', 'Star')
    $w = @($BONUS_W_HEART, $BONUS_W_MILK, $BONUS_W_SHIELD, $BONUS_W_STAR)
    if ($S.Level -ge $CFG.MaxLevel) { $w[1] = 0 }
    $total = 0.0
    foreach ($wi in $w) { $total += [math]::Max(0.0, [double]$wi) }
    if ($total -le 0) { return }
    $roll = $rng.NextDouble() * $total
    $k = -1
    for ($i = 0; $i -lt 4; $i++) {
        $wi = [math]::Max(0.0, [double]$w[$i])
        if ($wi -le 0) { continue }
        $k = $i
        $roll -= $wi
        if ($roll -lt 0) { break }
    }
    if ($k -lt 0) { return }
    $S.Bonuses.Add(@{
        Kind = $kinds[$k]; Y = -30.0; Phase = $rng.NextDouble() * 6.28
        X = 30 + $rng.NextDouble() * [math]::Max(1.0, $SCR_W - 60)
    })
}

# Effet d'un bonus ramassé
function Collect-Bonus($b) {
    $py = $b.Y - 24
    switch ($b.Kind) {
        'Heart' {
            $S.Lives = $S.Lives + 1      # s'ajoute même au-dessus du nombre de vies de départ
            Add-Popup $b.X $py '+1 vie' $BR.HeartOn
            Play-Sound 'BonusHeart'
        }
        'Milk' {
            if ($S.Level -lt $CFG.MaxLevel) {
                $S.Level = $S.Level + 1
                Add-Popup $b.X $py ("Tir niveau {0}" -f ($S.Level + 1)) $BR.White
            } else {
                Add-Popup $b.X $py 'Tir au maximum' $BR.White
            }
            Play-Sound 'BonusMilk'
        }
        'Shield' {
            $S.Shield = $CFG.ShieldDuration
            Add-Popup $b.X $py ("Bouclier {0:0} s" -f $CFG.ShieldDuration) $BR.Cyan
            Play-Sound 'BonusShield'
        }
        'Star' {
            $S.StarFlash = 0.35
            $S.Shake = [math]::Max($S.Shake, 0.3)
            foreach ($en in $S.Enemies) { Destroy-Enemy $en }
            $S.Enemies.Clear()
            if ($STAR_CLEARS_SHOTS) {
                foreach ($ms in $S.Missiles) { Destroy-Missile $ms }
                $S.Missiles.Clear()
                $S.EBullets.Clear()
            }
            Add-Popup $b.X $py 'NOVA !' $BR.Pink
            Play-Sound 'BonusStar'
        }
    }
}

# Chronomètre du bouclier, apparition, défilement et ramassage des bonus (contact physique avec le chat uniquement)
function Update-Bonuses([double]$dt) {
    $pl = $S.Player
    if ($S.Shield -gt 0) { $S.Shield = [math]::Max(0.0, $S.Shield - $dt) }
    $S.BonusT -= $dt
    if ($S.BonusT -le 0) {
        Spawn-Bonus
        $S.BonusT = Get-BonusDelay
    }
    for ($i = $S.Bonuses.Count - 1; $i -ge 0; $i--) {
        $b = $S.Bonuses[$i]
        $b.Y += $CFG.Scroll * $dt      # défile à la vitesse du décor
        if ($b.Y -gt ($SCR_H + 30)) { $S.Bonuses.RemoveAt($i); continue }
        if ([math]::Abs($pl.X - $b.X) -lt (($PW / 2.0) + 14) -and [math]::Abs($pl.Y - $b.Y) -lt (($PH / 2.0) + 14)) {
            $S.Bonuses.RemoveAt($i)
            Collect-Bonus $b
        }
    }
}

# Une image de jeu. Les sous-fonctions qui peuvent faire perdre le joueur sont suivies d'un test de mode.
function Update-Game([double]$dt) {
    # hors partie en cours (pause, confirmation, victoire, défaite) : le chat ne bouge plus, donc plus de son
    if ($S.Mode -ne 'Playing' -and $S.Player.Dir -ne 0) { Stop-MoveSounds; $S.Player.Dir = 0 }
    Update-BeamSounds
    if ($S.Mode -eq 'Paused' -or $S.Mode -eq 'Confirm') { return }
    $S.T += $dt
    Update-Background $dt
    Update-Effects $dt
    if ($S.Mode -ne 'Playing') { return }

    # --- Chrono : victoire ---
    $S.Elapsed += $dt
    $S.Diff = Get-Difficulty
    if ($S.Elapsed -ge $CFG.Duration) {
        $S.Elapsed = $CFG.Duration
        $S.Mode = 'Win'
        Play-Sound 'Win'
        foreach ($en in $S.Enemies) { Add-Explosion $en.X $en.Y 14 1.0 }
        foreach ($ms in $S.Missiles) { Add-Explosion $ms.X $ms.Y 8 0.6 }
        $S.Enemies.Clear(); $S.EBullets.Clear(); $S.Missiles.Clear(); $S.Bonuses.Clear(); $S.Shield = 0.0
        return
    }

    Update-Player $dt
    Update-Powers $dt
    Update-Bonuses $dt
    Update-Spawner $dt
    Update-Enemies $dt
    if ($S.Mode -ne 'Playing') { return }
    Update-Missiles $dt
    if ($S.Mode -ne 'Playing') { return }
    Update-EnemyBullets $dt
}
#endregion

#region ===== Rendu =====
# Les primitives [NyanGfx]::Rect / Ell / Poly (code C# plus haut) font les conversions en 'single'.
# Dans une liste de nombres PowerShell, la virgule est plus prioritaire que + et - : on parenthèse chaque calcul.

function Draw-Heart($g, [double]$x, [double]$y, [double]$sz, $hb) {
    [NyanGfx]::Ell($g, $hb, $x, $y, $sz / 2, $sz / 2)
    [NyanGfx]::Ell($g, $hb, $x + $sz / 2, $y, $sz / 2, $sz / 2)
    [NyanGfx]::Poly($g, $hb, $null, [double[]]@(($x + 0.5), ($y + $sz * 0.3), ($x + $sz - 0.5), ($y + $sz * 0.3), ($x + $sz / 2), ($y + $sz * 0.95)))
}

function Draw-Nyan($g, [double]$cx, [double]$cy, [double]$t) {
    # Arc-en-ciel ondulé
    for ($i = 0; $i -lt 9; $i++) {
        $rx   = $cx - 24 - ($i * 8)
        $wave = [math]::Sin($t * 14 + $i * 0.9) * 3
        for ($bi = 0; $bi -lt 6; $bi++) {
            [NyanGfx]::Rect($g, $RB[$bi], $rx, $cy - 15 + $bi * 5 + $wave, 9, 5)
        }
    }
    $by = $cy + [math]::Round([math]::Sin($t * 10) * 1.5)

    # Queue
    [NyanGfx]::Ell($g, $BR.Gray, $cx - 40, $by - 3, 16, 9)
    # Pattes
    for ($k = 0; $k -lt 4; $k++) {
        $lx = $cx - 22 + $k * 13 + [math]::Sin($t * 14 + $k * 1.6) * 2
        [NyanGfx]::Rect($g, $BR.Gray, $lx, $by + 15, 8, 8)
    }
    # Pop-tart
    [NyanGfx]::Rect($g, $BR.Tan, $cx - 26, $by - 17, 40, 34)
    $g.DrawRectangle($PEN_BLACK, [single]($cx - 26), [single]($by - 17), [single]40, [single]34)
    [NyanGfx]::Rect($g, $BR.Pink, $cx - 22, $by - 13, 32, 26)
    foreach ($sp in $NYAN_SPOTS) {
        [NyanGfx]::Rect($g, $BR.PinkDk, $cx + $sp[0], $by + $sp[1], 3, 3)
    }
    # Oreilles
    [NyanGfx]::Poly($g, $BR.Gray, $null, [double[]]@(($cx + 9), ($by - 6), ($cx + 11), ($by - 21), ($cx + 20), ($by - 11)))
    [NyanGfx]::Poly($g, $BR.Gray, $null, [double[]]@(($cx + 24), ($by - 11), ($cx + 31), ($by - 21), ($cx + 33), ($by - 6)))
    # Tête
    [NyanGfx]::Ell($g, $BR.Gray, $cx + 6, $by - 12, 30, 26)
    $g.DrawEllipse($PEN_BLACK, [single]($cx + 6), [single]($by - 12), [single]30, [single]26)
    # Visage
    [NyanGfx]::Ell($g, $BR.Black, $cx + 15, $by - 4, 4, 5)
    [NyanGfx]::Ell($g, $BR.Black, $cx + 26, $by - 4, 4, 5)
    [NyanGfx]::Ell($g, $BR.Cheek, $cx + 10, $by + 3, 6, 5)
    [NyanGfx]::Ell($g, $BR.Cheek, $cx + 29, $by + 3, 6, 5)
    $g.DrawLine($PEN_BLACK, [single]($cx + 19), [single]($by + 6), [single]($cx + 26), [single]($by + 6))
}

# Flamme de réacteur : triangle orange dont la base est en ($x, $y) et la pointe $len plus haut
function Draw-Flame($g, [double]$x, [double]$y, [double]$len) {
    [NyanGfx]::Poly($g, $BR.Orange, $null, [double[]]@(($x - 5), $y, ($x + 5), $y, $x, ($y - $len)))
}

function Draw-Enemy($g, $en) {
    $x = [double]$en.X; $y = [double]$en.Y
    $fl = 6 + $rng.Next(0, 6)
    if ($en.Type -eq 0) {
        # Éclaireur : nez vers le bas
        $body = if ($en.Flash -gt 0) { $BR.White } else { $BR.Green }
        Draw-Flame $g $x ($y - 17) $fl
        [NyanGfx]::Poly($g, $body, $PEN_BLACK, [double[]]@(
            $x, ($y + 17), ($x + 17), ($y - 6), ($x + 10), ($y - 17), ($x - 10), ($y - 17), ($x - 17), ($y - 6)))
        [NyanGfx]::Ell($g, $BR.Cyan, $x - 5, $y - 6, 10, 13)
    } elseif ($en.Type -eq 2) {
        # Lanceur de missiles : rare, vaisseau-mère large (les nacelles clignotent juste avant un tir)
        $body = if ($en.Flash -gt 0) { $BR.White } else { $BR.Maroon }
        $pod  = if ($en.State -ge 1 -and $en.ShootT -lt 0.5 -and ([int][math]::Floor($S.T * 16)) % 2 -eq 0) { $BR.Red } else { $BR.Yellow }
        Draw-Flame $g ($x - 18) ($y - 18) $fl
        Draw-Flame $g ($x + 18) ($y - 18) $fl
        [NyanGfx]::Poly($g, $body, $PEN_BLACK, [double[]]@(
            $x, ($y + 18), ($x + 28), ($y - 2), ($x + 22), ($y - 18), ($x - 22), ($y - 18), ($x - 28), ($y - 2)))
        [NyanGfx]::Rect($g, $pod, $x - 27, $y - 9, 9, 14)
        [NyanGfx]::Rect($g, $pod, $x + 18, $y - 9, 9, 14)
        [NyanGfx]::Ell($g, $BR.Yellow, $x - 8, $y - 8, 16, 16)
        [NyanGfx]::Ell($g, $BR.Red, $x - 4, $y - 4, 8, 8)
    } else {
        # Lourd : plus gros, 3 PV
        $body = if ($en.Flash -gt 0) { $BR.White } else { $BR.Purple }
        Draw-Flame $g ($x - 12) ($y - 22) $fl
        Draw-Flame $g ($x + 12) ($y - 22) $fl
        [NyanGfx]::Poly($g, $body, $PEN_BLACK, [double[]]@(
            $x, ($y + 22), ($x + 25), ($y - 2), ($x + 25), ($y - 14), ($x + 12), ($y - 22),
            ($x - 12), ($y - 22), ($x - 25), ($y - 14), ($x - 25), ($y - 2)))
        [NyanGfx]::Ell($g, $BR.Red, $x - 7, $y - 6, 14, 14)
    }
}

function Draw-Missile($g, $ms) {
    $x = [double]$ms.X; $y = [double]$ms.Y
    $ca = [math]::Cos($ms.Ang); $sa = [math]::Sin($ms.Ang)
    $fl = 8 + $rng.Next(0, 6)
    [NyanGfx]::Poly($g, $BR.Orange, $null, [double[]]@(
        ($x - $ca * 7 - $sa * 3), ($y - $sa * 7 + $ca * 3),
        ($x - $ca * 7 + $sa * 3), ($y - $sa * 7 - $ca * 3),
        ($x - $ca * (7 + $fl)),   ($y - $sa * (7 + $fl))))
    $bb = if ($ms.Lost) { $BR.Gray } elseif (([int][math]::Floor($S.T * 12)) % 2 -eq 0) { $BR.Red } else { $BR.Yellow }   # clignote = danger ; gris = a perdu sa cible
    [NyanGfx]::Poly($g, $bb, $null, [double[]]@(
        ($x + $ca * 11),          ($y + $sa * 11),
        ($x - $ca * 8 - $sa * 5), ($y - $sa * 8 + $ca * 5),
        ($x - $ca * 8 + $sa * 5), ($y - $sa * 8 - $ca * 5)))
    [NyanGfx]::Ell($g, $BR.White, $x + $ca * 4 - 2, $y + $sa * 4 - 2, 4, 4)
}

# Étoile à 5 branches (rayon extérieur $ro, intérieur $ri, rotation $rot) centrée en ($x, $y)
function Draw-StarShape($g, $fill, $pen, [double]$x, [double]$y, [double]$ro, [double]$ri, [double]$rot) {
    $pts = New-Object 'System.Collections.Generic.List[double]'
    for ($i = 0; $i -lt 10; $i++) {
        $r = if (($i % 2) -eq 0) { $ro } else { $ri }
        $a = $rot + $i * [math]::PI / 5 - [math]::PI / 2
        $pts.Add($x + [math]::Cos($a) * $r)
        $pts.Add($y + [math]::Sin($a) * $r)
    }
    [NyanGfx]::Poly($g, $fill, $pen, $pts.ToArray())
}

# Objet bonus : halo qui pulse + dessin selon le type (Heart | Milk | Shield | Star)
function Draw-Bonus($g, $b) {
    $x = [double]$b.X
    $y = [double]$b.Y + [math]::Sin($S.T * 4 + $b.Phase) * 3
    $hr = 26.0 * (1.0 + 0.12 * [math]::Sin($S.T * 6 + $b.Phase))
    [NyanGfx]::Ell($g, $BR.Halo, $x - $hr, $y - $hr, 2 * $hr, 2 * $hr)
    switch ($b.Kind) {
        'Heart' {
            Draw-Heart $g ($x - 13) ($y - 12) 26 $BR.HeartOn
            [NyanGfx]::Ell($g, $BR.White, $x - 9, $y - 9, 5, 4)
        }
        'Milk' {
            [NyanGfx]::Ell($g, $BR.Tan, $x - 5, $y - 20, 10, 12)              # tétine
            [NyanGfx]::Rect($g, $BR.Pink, $x - 11, $y - 10, 22, 5)           # bague
            [NyanGfx]::Rect($g, $BR.Glass, $x - 9, $y - 5, 18, 25)           # biberon
            [NyanGfx]::Rect($g, $BR.White, $x - 9, $y + 3, 18, 17)           # lait
            foreach ($mk in 5, 11, 17) { [NyanGfx]::Rect($g, $BR.Gray, $x + 1, $y + $mk, 8, 2) }   # graduations
            $g.DrawRectangle($PEN_BLACK, [single]($x - 9), [single]($y - 5), [single]18, [single]25)
        }
        'Shield' {
            [NyanGfx]::Poly($g, $BR.Cyan, $PEN_BLACK, [double[]]@(($x - 15), ($y - 16), ($x + 15), ($y - 16), ($x + 15), ($y + 2), $x, ($y + 18), ($x - 15), ($y + 2)))
            [NyanGfx]::Poly($g, $BR.ShieldBl, $null, [double[]]@(($x - 10), ($y - 11), ($x + 10), ($y - 11), ($x + 10), $y, $x, ($y + 12), ($x - 10), $y))
            [NyanGfx]::Rect($g, $BR.White, $x - 2, $y - 8, 4, 14)
            [NyanGfx]::Rect($g, $BR.White, $x - 6, $y - 4, 12, 4)
        }
        'Star' {
            $rot = $S.T * 1.8
            $sb = if (([int][math]::Floor($S.T * 8)) % 2 -eq 0) { $BR.Pink } else { $BR.PinkDk }
            Draw-StarShape $g $sb $PEN_BLACK $x $y 20 9 $rot
            Draw-StarShape $g $BR.White $null $x $y 10 4.5 $rot
            for ($k = 0; $k -lt 4; $k++) {                                    # étincelles qui tournent autour
                $sa = $S.T * 2.5 + $k * [math]::PI / 2
                $sr = 28 + [math]::Sin($S.T * 7 + $k * 2) * 4
                $sx = $x + [math]::Cos($sa) * $sr
                $sy = $y + [math]::Sin($sa) * $sr
                [NyanGfx]::Rect($g, $BR.White, $sx - 1, $sy - 4, 2, 8)
                [NyanGfx]::Rect($g, $BR.White, $sx - 4, $sy - 1, 8, 2)
            }
        }
    }
}

# Hauteur réelle d'un texte (retours à la ligne automatiques inclus) + petite marge de sécurité
function Measure-Text($g, [string]$text, $font, [double]$w, $fmt) {
    if ($text -eq '') { return [double]($font.Height * 0.6) }
    $sz = $g.MeasureString($text, $font, [int][math]::Ceiling($w), $fmt)
    return [double]([math]::Ceiling($sz.Height) + 4)
}

# Dessine un texte dans un cadre dont la hauteur est mesurée (jamais coupé) et renvoie cette hauteur
function Draw-Text($g, [string]$text, $font, $brush, [double]$x, [double]$y, [double]$w, $fmt) {
    $h = Measure-Text $g $text $font $w $fmt
    if ($text -ne '') {
        $g.DrawString($text, $font, $brush, [System.Drawing.RectangleF]::new([single]$x, [single]$y, [single]$w, [single]$h), $fmt)
    }
    return $h
}

function Draw-Overlay($g, [string]$title, [string[]]$lines, $titleBrush) {
    [NyanGfx]::Rect($g, $BR.Dim, 0, 0, $SCR_W, $SCR_H)
    $x = 20.0
    $w = [math]::Max(100.0, $SCR_W - 40.0)
    $gapT = 14.0; $gapL = 6.0

    # 1re passe : hauteur totale du bloc, pour le centrer verticalement
    $total = (Measure-Text $g $title $FT.Title $w $SF_C) + $gapT
    foreach ($ln in $lines) { $total += (Measure-Text $g $ln $FT.Normal $w $SF_C) + $gapL }
    $y = [math]::Max(10.0, ($SCR_H - $total) / 2.0)

    # 2e passe : dessin
    $y += (Draw-Text $g $title $FT.Title $titleBrush $x $y $w $SF_C) + $gapT
    foreach ($ln in $lines) {
        $y += (Draw-Text $g $ln $FT.Normal $BR.White $x $y $w $SF_C) + $gapL
    }
}

# Décor : dégradé, planètes, étoiles (sans secousse d'écran)
function Draw-Background($g) {
    [NyanGfx]::Rect($g, $GRAD, 0, 0, $SCR_W, $SCR_H)
    foreach ($pt in $S.Planets) {
        [NyanGfx]::Ell($g, $PLB[$pt.C], $pt.X - $pt.R, $pt.Y - $pt.R, 2 * $pt.R, 2 * $pt.R)
        [NyanGfx]::Ell($g, $PLB[$pt.C], $pt.X - $pt.R * 0.6, $pt.Y - $pt.R * 0.7, $pt.R * 0.7, $pt.R * 0.7)
    }
    foreach ($st in $S.Stars) {
        [NyanGfx]::Rect($g, $STAR_B[$st.L], $st.X, $st.Y, 1 + $st.L, 2 + 2 * $st.L)
    }
}

# Pouvoir 1 : un rayon arc-en-ciel de chaque côté du chat, sur toute la largeur de l'écran
function Draw-Beam1($g) {
    $pl = $S.Player
    $bk = [math]::Min(1.0, [math]::Min($S.Beam / 0.2, ($CFG.BeamDuration - $S.Beam) / 0.06 + 0.2))   # apparition et extinction rapides
    $bk = [math]::Max(0.0, $bk) * (0.85 + 0.15 * [math]::Sin($S.T * 60))
    $bhh = 17.0 * $bk
    $shift = [int][math]::Floor($S.T * 20)
    foreach ($seg in @(@(0.0, ($pl.X - 24)), @(($pl.X + 38), $SCR_W))) {
        $sx = $seg[0]; $swd = $seg[1] - $seg[0]
        if ($swd -le 0) { continue }
        for ($bi = 0; $bi -lt 6; $bi++) {
            [NyanGfx]::Rect($g, $RB[($bi + $shift) % 6], $sx, $pl.Y - $bhh + $bi * ($bhh / 3.0), $swd, ($bhh / 3.0) + 0.5)
        }
        [NyanGfx]::Rect($g, $BR.White, $sx, $pl.Y - $bhh * 0.22, $swd, $bhh * 0.44)
    }
}

# Pouvoir 2 : large rayon vertical arc-en-ciel, du chat jusqu'en haut de l'écran
function Draw-Beam2($g) {
    $pl = $S.Player
    $k2 = [math]::Min(1.0, [math]::Min($S.Beam2 / 0.12, ($CFG.Beam2Duration - $S.Beam2) / 0.05 + 0.3))
    $k2 = [math]::Max(0.0, $k2) * (0.9 + 0.1 * [math]::Sin($S.T * 70))
    $hw  = $CFG.Beam2Half * $k2
    $cx2 = $pl.X + 8
    $sw2 = 2 * $hw / 6
    $shift = [int][math]::Floor($S.T * 30)
    for ($bi = 0; $bi -lt 6; $bi++) {
        [NyanGfx]::Rect($g, $RB[($bi + $shift) % 6], $cx2 - $hw + $bi * $sw2, 0, $sw2 + 0.5, $pl.Y)
    }
    [NyanGfx]::Rect($g, $BR.White, $cx2 - $hw * 0.3, 0, $hw * 0.6, $pl.Y)
    [NyanGfx]::Ell($g, $BR.White, $cx2 - $hw * 0.8, $pl.Y - $hw * 0.35, $hw * 1.6, $hw * 0.7)   # éclat à la base du rayon
}

# Jauge d'un pouvoir : barre + texte (« prêt : touche » une fois pleine, clignote en jaune)
function Draw-PowerGauge($g, [double]$y, [double]$power, [double]$beamTimer, $idleBrush, [string]$label, [string]$key, [string]$activeText) {
    $full = $power -ge $CFG.BeamCost
    $frac = [math]::Min(1.0, $power / $CFG.BeamCost)
    $bar  = if ($beamTimer -gt 0) { $BR.White } elseif ($full -and ([int][math]::Floor($S.T * 6)) % 2 -eq 0) { $BR.Yellow } else { $idleBrush }
    [NyanGfx]::Rect($g, $BR.HeartOff, 10, $y, 150, 12)
    [NyanGfx]::Rect($g, $bar, 10, $y, 150 * $frac, 12)
    $txt = if ($beamTimer -gt 0) { $activeText } elseif ($full) { ("{0} prêt : {1}" -f $label, $key) } else { ("{0}  {1:0} %" -f $label, $power) }
    $g.DrawString($txt, $FT.Small, $BR.Star1, 168, ($y - 2))
}

function Draw-Hud($g) {
    # barre de progression du chrono
    $frac = [math]::Min(1.0, $S.Elapsed / $CFG.Duration)
    [NyanGfx]::Rect($g, $BR.Pink, 0, 0, $SCR_W * $frac, 5)
    # vies
    $nHearts = [math]::Max($CFG.Lives, $S.Lives)
    if ($nHearts -le 8) {
        for ($i = 0; $i -lt $nHearts; $i++) {
            $hb = if ($i -lt $S.Lives) { $BR.HeartOn } else { $BR.HeartOff }
            Draw-Heart $g (10 + $i * 28) 12 22 $hb
        }
    } else {
        Draw-Heart $g 10 12 22 $BR.HeartOn
        $g.DrawString(("× {0}" -f $S.Lives), $FT.Hud, $BR.White, 38, 10)
    }
    # score et difficulté
    $g.DrawString(("Score  {0}" -f $S.Score), $FT.Hud, $BR.White, 10, 40)
    $g.DrawString(("Difficulté  {0:0} %" -f ($S.Diff * 100)), $FT.Small, $BR.Star1, 10, (40 + $FT.Hud.Height + 2))
    # jauges des deux pouvoirs
    $gy = 40 + $FT.Hud.Height + 2 + $FT.Small.Height + 8
    Draw-PowerGauge $g $gy        $S.Power  $S.Beam  $BR.Cyan $BEAM_SQUIRT $KEY_BEAM  'RAYON !'
    Draw-PowerGauge $g ($gy + 18) $S.Power2 $S.Beam2 $BR.Pink $BEAM_PRISM $KEY_BEAM2 'RAYON LARGE !'
    # bonus actifs : niveau du tir normal et temps de bouclier restant
    $hy = $gy + 38
    if ($S.Level -gt 0) {
        $g.DrawString(("Tir niveau {0}/{1}" -f ($S.Level + 1), ($CFG.MaxLevel + 1)), $FT.Small, $BR.Yellow, 10, $hy)
        $hy += 18
    }
    if ($S.Shield -gt 0) {
        [NyanGfx]::Rect($g, $BR.HeartOff, 10, $hy + 2, 150, 10)
        [NyanGfx]::Rect($g, $BR.Cyan, 10, $hy + 2, 150 * ($S.Shield / $CFG.ShieldDuration), 10)
        $g.DrawString(("Bouclier  {0:0.0} s" -f $S.Shield), $FT.Small, $BR.Star1, 168, ($hy - 2))
    }
    # temps restant
    $rem = [math]::Max(0.0, $CFG.Duration - $S.Elapsed)
    [void](Draw-Text $g ("Temps  {0:0.0} s" -f $rem) $FT.Hud $BR.White 0 12 ($SCR_W - 10) $SF_R)
}

# Écran superposé selon le mode (menu, pause, abandon, victoire, défaite)
function Draw-Screen($g) {
    switch ($S.Mode) {
        'Menu' {
            Draw-Overlay $g 'NYAN SHOOTER' @(
                ("Survis {0} secondes face aux vaisseaux ennemis !" -f [int]$CFG.Duration),
                '',
                '←  →  ou  Q / D : se déplacer      Espace : tirer',
                ("{0} : {1}, rayon double-latéral (jauge pleine)" -f $KEY_BEAM, $BEAM_SQUIRT),
                ("{0} : {1}, puissant rayon frontal (jauge pleine)" -f $KEY_BEAM2, $BEAM_PRISM),
                'Bonus à TOUCHER (pas à tirer) : cœur = +1 vie, biberon = tir plus fort',
                ("bouclier = invincible {0:0} s et blesse au contact, étoile rose = détruit tous les ennemis" -f $SHIELD_DURATION),
                ("{0} : pause      Échap : abandonner la partie" -f $KEY_PAUSE),
                '',
                'Appuie sur ENTRÉE pour jouer') $BR.Pink
        }
        'Paused'  { Draw-Overlay $g 'PAUSE' @(("{0} pour reprendre" -f $KEY_PAUSE)) $BR.Yellow }
        'Confirm' { Draw-Overlay $g 'ABANDONNER ?' @('Tu perdras la partie en cours.', '', 'ENTRÉE ou O : abandonner', 'ÉCHAP ou N : continuer') $BR.Orange }
        'Win'     { Draw-Overlay $g 'VICTOIRE !' @(("Tu as survécu {0} s" -f [int]$CFG.Duration), ("Score : {0}" -f $S.Score), '', 'ENTRÉE pour rejouer') $BR.Green }
        'Lose'    { Draw-Overlay $g 'GAME OVER' @(("Tu as tenu {0:0.0} s sur {1}" -f $S.Elapsed, [int]$CFG.Duration), ("Score : {0}" -f $S.Score), '', 'ENTRÉE pour rejouer') $BR.Red }
    }
}

function Draw-Scene([System.Drawing.Graphics]$g) {
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'

    # Décor (sans secousse)
    $g.ResetTransform()
    $g.ScaleTransform([single]$SCALE, [single]$SCALE)
    Draw-Background $g

    # Entités (avec secousse d'écran)
    $gstate = $g.Save()
    if ($S.Shake -gt 0) {
        $k = $S.Shake / 0.35
        $g.TranslateTransform([single](($rng.NextDouble() - 0.5) * 14 * $k), [single](($rng.NextDouble() - 0.5) * 14 * $k))
    }

    foreach ($ls in $S.Lasers) {
        [NyanGfx]::Rect($g, $RB[[int]([math]::Abs([math]::Floor($ls.Y / 14))) % 6], $ls.X - $ls.HW, $ls.Y - 10, 2 * $ls.HW, 20)
        [NyanGfx]::Rect($g, $BR.White, $ls.X - $ls.HW / 2, $ls.Y - 8, $ls.HW, 16)
    }
    foreach ($en in $S.Enemies) { Draw-Enemy $g $en }
    foreach ($eb in $S.EBullets) {
        [NyanGfx]::Ell($g, $BR.Bullet, $eb.X - 4, $eb.Y - 4, 8, 8)
        [NyanGfx]::Ell($g, $BR.White,  $eb.X - 2, $eb.Y - 2, 4, 4)
    }
    foreach ($ms in $S.Missiles) { Draw-Missile $g $ms }
    foreach ($bo in $S.Bonuses) { Draw-Bonus $g $bo }

    if ($S.Mode -ne 'Lose') {
        if ($S.Beam  -gt 0) { Draw-Beam1 $g }
        if ($S.Beam2 -gt 0) { Draw-Beam2 $g }
        $pl = $S.Player
        if ($S.Invincible -le 0 -or (([int][math]::Floor($S.Invincible * 14)) % 2) -eq 0) {
            Draw-Nyan $g $pl.X $pl.Y $S.T
        }
        # bouclier : bulle autour du chat (elle clignote pendant les 2 dernières secondes)
        if ($S.Shield -gt 0 -and ($S.Shield -gt 2.0 -or ([int][math]::Floor($S.T * 10)) % 2 -eq 0)) {
            [NyanGfx]::Ell($g, $BR.ShieldFill, $pl.X - 54, $pl.Y - 40, 104, 80)
            $g.DrawEllipse($PEN_SHIELD, [single]($pl.X - 54), [single]($pl.Y - 40), [single]104, [single]80)
        }
    }

    foreach ($pa in $S.Particles) {
        $fr = $pa.Life / $pa.Max
        $pb = if ($fr -gt 0.66) { $BR.White } elseif ($fr -gt 0.4) { $BR.Yellow } elseif ($fr -gt 0.2) { $BR.Orange } else { $BR.DarkRed }
        $sz = $pa.Size * $fr + 1
        [NyanGfx]::Ell($g, $pb, $pa.X - $sz / 2, $pa.Y - $sz / 2, $sz, $sz)
    }
    foreach ($rg in $S.Rings) {
        $fr = $rg.Life / $rg.Max
        $rr = $rg.R * (1 - $fr) + 6
        $rc = if ($fr -gt 0.6) { $BR.White } elseif ($fr -gt 0.3) { $BR.Yellow } else { $BR.Orange }
        [NyanGfx]::Ell($g, $rc, $rg.X - $rr, $rg.Y - $rr, 2 * $rr, 2 * $rr)
    }
    $g.Restore($gstate)

    # flash rose de l'étoile, puis textes flottants des bonus ramassés
    if ($S.StarFlash -gt 0) { [NyanGfx]::Rect($g, $BR.Flash, 0, 0, $SCR_W, $SCR_H) }
    foreach ($pp in $S.Popups) {
        $px = [math]::Max(100.0, [math]::Min($SCR_W - 100.0, [double]$pp.X))
        $g.DrawString($pp.Text, $FT.Hud, $BR.Black, [System.Drawing.RectangleF]::new([single]($px - 99), [single]($pp.Y + 1), [single]200, [single]26), $SF_C)
        $g.DrawString($pp.Text, $FT.Hud, $pp.Brush,  [System.Drawing.RectangleF]::new([single]($px - 100), [single]$pp.Y, [single]200, [single]26), $SF_C)
    }

    Draw-Hud $g
    Draw-Screen $g
}
#endregion

#region ===== Fenêtre, entrées et boucle =====
$form.Text          = 'Nyan Shooter'
$form.StartPosition = 'CenterScreen'
$form.BackColor     = [System.Drawing.Color]::Black
$form.KeyPreview    = $true

# Double buffering (propriété protégée -> réflexion)
$dbProp = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic')
$dbProp.SetValue($form, $true, $null)

$form.Add_Paint({
    param($sender, $ev)
    Draw-Scene $ev.Graphics
})

$form.Add_KeyDown({
    param($sender, $ev)
    $key = $ev.KeyCode.ToString()
    # Le clavier répète KeyDown tant qu'une touche reste enfoncée : les actions ponctuelles
    # (pouvoirs, pause, Échap, Entrée...) ne se déclenchent qu'à la première pression.
    if ($S.Keys.Add($key)) {
        if ($S.Mode -eq 'Playing') {
            if ($key -eq $KEY_BEAM)  { $S.BeamRequest  = $true }
            if ($key -eq $KEY_BEAM2) { $S.Beam2Request = $true }
        }
        switch ($key) {
            { $_ -eq 'Return' -or $_ -eq 'Enter' } {
                if ($S.Mode -eq 'Menu' -or $S.Mode -eq 'Win' -or $S.Mode -eq 'Lose') { Reset-Game; $S.Mode = 'Playing' }
                elseif ($S.Mode -eq 'Confirm') { Abandon-Game }
            }
            { $_ -eq $KEY_PAUSE } {
                if ($S.Mode -eq 'Playing') { $S.Mode = 'Paused' }
                elseif ($S.Mode -eq 'Paused') { $S.Mode = 'Playing' }
            }
            'Escape' {
                # en partie (ou en pause) : propose d'abandonner ; si la demande est déjà affichée : annule
                if ($S.Mode -eq 'Playing' -or $S.Mode -eq 'Paused') { $S.ConfirmFrom = $S.Mode; $S.Mode = 'Confirm' }
                elseif ($S.Mode -eq 'Confirm') { $S.Mode = $S.ConfirmFrom }
            }
            'O' { if ($S.Mode -eq 'Confirm') { Abandon-Game } }
            'N' { if ($S.Mode -eq 'Confirm') { $S.Mode = $S.ConfirmFrom } }
        }
    }
    if ($key -in 'Space', 'Left', 'Right', 'Up', 'Down') { $ev.Handled = $true; $ev.SuppressKeyPress = $true }
})

$form.Add_KeyUp({
    param($sender, $ev)
    [void]$S.Keys.Remove($ev.KeyCode.ToString())
})

# Perte du focus : pause automatique
$form.Add_Deactivate({
    $S.Keys.Clear()
    if ($S.Mode -eq 'Playing') { $S.Mode = 'Paused' }
})

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 15
$timer.Add_Tick({
    $now = $sw.Elapsed.TotalSeconds
    $dt  = [math]::Min($now - $S.Last, 0.05)
    $S.Last = $now
    Update-Game $dt
    Update-Music
    $form.Invalidate()
})

$form.Add_FormClosed({ $timer.Stop(); $timer.Dispose() })

$timer.Start()
[void]$form.ShowDialog()

# Arrêt des sons
foreach ($pool in $SND.Pools.Values) { foreach ($mp in $pool) { $mp.Stop(); $mp.Close() } }

# Nettoyage des ressources GDI+
@($BR.Values) + $RB + $PLB | ForEach-Object { $_.Dispose() }
@($PEN_BLACK, $PEN_SHIELD, $GRAD, $SF_C, $SF_R) + @($FT.Values) | ForEach-Object { $_.Dispose() }
$form.Dispose()
#endregion
