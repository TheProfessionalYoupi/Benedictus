# ==========================================================================
#  KAÏRA SIMULATOR, BÂTARD  -  PowerShell + Windows Forms (GDI+) + lecteur MP3
#
#  Lancement :  powershell -STA -ExecutionPolicy Bypass -File .\KairaSimulator.ps1
#  Sons      :  MP3 dans "..\Content\Ressources\Kaira" (voir la section SON des réglages) :
#               6 musiques (titre, jeu, finale, victoire, pause, game over) + bruitages. Fichier absent = silence.
#
#  Organisation du script (chercher le titre en majuscules) :
#    RÉGLAGES                    tout ce qui se règle : sons, touches, fenêtre, gameplay, personnages, textes
#    OUTILS                      variables d'exécution, pinceaux / stylos en cache, fonctions utilitaires
#    SONS                        lecteurs MP3, musiques (une par mode de jeu), bruitages
#    ÉTAT DE LA PARTIE           $ST (la partie), $AMB (ambiance), Reset-Game
#    LOGIQUE DU JEU              intrus, défis, actions du joueur, défaite, patrouilles, personnages occasionnels, victoire
#    DÉCOR ET AMBIANCE           ciel dynamique, immeubles, fenêtres qui s'allument, circulation
#    DESSIN                      personnages, HUD, défis, écrans (Draw-Scene est le point d'entrée)
#    FENÊTRE ET BOUCLE           formulaire, clavier, timer : Update (logique) puis Invalidate (dessin) à chaque tick
#
#  Fiction absurde. Fumer nuit à la santé.
# ==========================================================================

if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA' -and $PSCommandPath) {
    Start-Process powershell.exe -ArgumentList '-STA','-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`""
    exit
}

# Rendu net quelle que soit l'échelle Windows (100 %, 125 %, 150 %...) :
# le processus est déclaré DPI-aware (Windows ne l'étire plus en bitmap), et le jeu est
# dessiné en coordonnées logiques 960x600 (16:10) puis mis à l'échelle en vectoriel.
try {
    Add-Type -Namespace KairaWin -Name Dpi -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
    [void][KairaWin.Dpi]::SetProcessDPIAware()
} catch { }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, PresentationCore, WindowsBase
[System.Windows.Forms.Application]::EnableVisualStyles()

# ==========================================================================
#  RÉGLAGES  -  tout ce qui se règle (son, touches, gameplay) est dans cette section
# ==========================================================================

# ------------------------------------------------------------------------- SON
# Dossiers des MP3 (même principe que NyanShooter) : un son = un chemin complet construit avec Join-Path.
# Un fichier absent = simplement pas de son (avertissement dans la console).
$SCRIPT_DIR = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path $PSCommandPath } else { [AppDomain]::CurrentDomain.BaseDirectory }
$RDIR = "$SCRIPT_DIR\..\Content\Ressources\Kaira\"
$ODIR = "$SCRIPT_DIR\..\Content\Ressources\"
$SOUNDS = @{
    # Musiques (une seule à la fois, en boucle)
    MusicTitle       = Join-Path $RDIR 'DaPoliceSound.mp3'          # écran de démarrage
    MusicGame        = Join-Path $RDIR 'GangstaRapInstrumental.mp3' # partie en cours (reprend où elle s'était arrêtée après la pause)
    MusicWin         = Join-Path $RDIR 'GangstaBeat.mp3'            # écran de victoire (sans ce fichier, la musique finale continue)
    MusicFinale      = Join-Path $RDIR 'RapRapBeat.mp3'             # réputation à 100 % : décompte de victoire (la musique de jeu est suspendue, et reprend si la réputation retombe)
    MusicPause       = Join-Path $ODIR 'PtitePause.mp3'             # écran de pause
    MusicGameOver    = Join-Path $ODIR 'LooserGirl.mp3'             # game over, après l'arrestation
    # Intro (jouée une seule fois, quand on lance la partie depuis le menu ; pas au "rejouer" après un game over)
    GameIntro        = Join-Path $RDIR 'Yo.mp3'                     # peut évoluer en enregistrement sur-mesure
    # Actions du joueur
    CoupVide         = Join-Path $RDIR 'Sfx_Fuq.mp3'                # coup sans cible
    Coup             = Join-Path $RDIR 'Sfx_Punch.mp3'              # coup sur un intrus + chaque mot de la baston
    InteractInBench  = Join-Path $RDIR 'YeahZen.mp3'                # s'allonge sur le banc
    InteractOutBench = Join-Path $RDIR 'Sfx_DaFuq.mp3'              # se relève du banc
    InteractBush     = Join-Path $RDIR 'Sfx_Bush.mp3'               # se cache / sort du buisson
    # Bruitages
    IntruderComes    = Join-Path $RDIR 'Sfx_Hey.mp3'                # un intrus arrive
    IntruderLeaves   = Join-Path $RDIR 'Flee.mp3'                 # un intrus quitte l'écran
    IntruderFlees    = Join-Path $RDIR 'Flee.mp3'                   # au moins un intrus fuit les keufs
    Squat            = Join-Path $RDIR 'Huh.mp3'                    # un intrus s'installe au banc
    KnockDown        = Join-Path $RDIR 'Sfx_Punch.mp3'              # un intrus t'éjecte du banc à coups de poing
    DefiStart        = Join-Path $RDIR 'Challenge.mp3'              # début d'un mini-défi
    DefiWin          = Join-Path $RDIR 'Sfx_Hehe.mp3'               # défi gagné
    DefiLose         = Join-Path $ODIR 'UndertakerBell.mp3'         # défi perdu
    DefiDraw         = Join-Path $RDIR 'Sfx_Fuq.mp3'                # égalité dans un défi (on rejoue)
    DefiRefuse       = Join-Path $ODIR 'UndertakerBell.mp3'         # défi refusé (demi-défaite)
    DealerComes      = Join-Path $RDIR 'Sfx_Hey.mp3'                # un dealer apparaît (bonus rare)
    DealerDeal       = Join-Path $RDIR 'Sfx_Hehe.mp3'               # le dealer file ses pétards
    Sirene           = Join-Path $RDIR 'Sfx_PoliceSiren.mp3'        # alerte : les keufs arrivent (boucle)
    GangApproach     = Join-Path $RDIR 'DaPoliceSound.mp3'          # alerte : les dealers armés (AK-47) arrivent (boucle)
    Search           = Join-Path $ODIR 'Heartbeat.mp3'              # les keufs recherchent le joueur (boucle)
    Arrestation      = Join-Path $RDIR 'SadBeat.mp3'                # transition vers le game over
    # Personnages speciaux
    DogPee           = Join-Path $RDIR 'Pee.mp3'                    # le chien lève la patte (PSSSS)
    RapBeat          = Join-Path $RDIR 'Challenge.mp3'              # le rappeur lance son beat en s'installant
    RapHit           = Join-Path $RDIR 'Yo.mp3'                     # battle de rap : note réussie
    RapMiss          = Join-Path $RDIR 'Sfx_Fuq.mp3'                # battle de rap : note ratée
    MomComes         = Join-Path $RDIR 'Hey-f.mp3'                  # la maman à poussette arrive
    MomShush         = Join-Path $ODIR 'QuietShh.mp3'               # « Chhhut ! » (elle te fait taire / le bébé se réveille)
    MomHit           = Join-Path $ODIR 'GirlHitScream.mp3'          # tu as frappé la maman : HONTE
    BabyCry          = Join-Path $RDIR 'BabyCry.mp3'                # l'issue d'un défi près de la poussette réveille le bébé : il pleure (coupé quand la maman quitte l'écran)
    GerardComes      = Join-Path $RDIR 'HubertEat.mp3'              # le livreur au colis arrive
    GerardDeliver    = Join-Path $RDIR 'HubertEat.mp3'              # colis réceptionné
    MomoComes        = Join-Path $RDIR 'Sfx_Hehe.mp3'               # le poto Momo arrive
    MomoChase        = Join-Path $RDIR 'Degage.mp3'                 # Momo chasse un intrus
    ScooterPass      = Join-Path $RDIR 'ScooterPassesBy.mp3'        # les ados en scooter arrivent (moteurs)
    ScooterHit       = Join-Path $RDIR 'Sfx_Punch.mp3'              # le joueur se fait renverser par un scooter
    PigeonFly        = Join-Path $RDIR 'Huh.mp3'                    # le pigeon bombardier se met en position au-dessus du joueur
    PigeonPoop       = Join-Path $RDIR 'Sfx_Fuq.mp3'                # la fiente atteint le joueur : SPLATCH
    DadComes         = Join-Path $RDIR 'Sfx_Hey.mp3'                # papa à poussette arrive (walking dad)
    DadHit           = Join-Path $RDIR 'Sfx_Punch.mp3'              # papa à poussette frappé : bonus
}
# Volumes par catégorie (0.0 à 1.0) - pas de réglage en jeu
#   Music = musiques (noms en Music*) / Player = actions du joueur / Sfx = tous les autres bruitages
$SND_VOL      = @{ Music = 0.5; Sfx = 0.7; Player = 0.8 }
$SND_PLAYER   = @('CoupVide', 'Coup', 'InteractInBench', 'InteractOutBench', 'InteractBush')   # sons de la catégorie Player
$SND_LOOP     = @('Sirene', 'GangApproach', 'Search')                    # bruitages en boucle jusqu'à ce que le jeu les arrête
# Délai minimum entre deux déclenchements d'un même son, en secondes (0 par défaut)
$SND_COOLDOWN = @{ Coup = 0.08; RapHit = 0.05; RapMiss = 0.05; InteractInBench = 0.1; InteractOutBench = 0.1; InteractBush = 0.1; IntruderComes = 0.5; IntruderLeaves = 0.4; Squat = 0.4 }
# Nombre de lecteurs par son : ils sont utilisés à tour de rôle pour que le même son puisse se chevaucher (1 par défaut)
$SND_POOL     = @{ Coup = 3; RapHit = 3; CoupVide = 2; IntruderComes = 2; IntruderLeaves = 2; Squat = 2 }

# --------------------------------------------------------------------- TOUCHES
$KEY = @{
    Left      = @('Left', 'Q');   Right    = @('Right', 'D')
    Interact  = @('Return');           Punch    = @('Space');  Pause = @('Escape', 'P')
    Quit      = @('Escape');      StartGame = @('Return', 'Space'); Restart = @('Return')
    DuelRefuse = @('X', 'Back')      # refuser un défi (le texte affiché dans le cadre du défi indique [X])
}

# --------------------------------------------------------------------- FENÊTRE
$WIN_SCREEN_RATIO = 0.75     # part de l'écran occupée par la fenêtre (ratio 16:10 toujours respecté)
$WIN_MIN_WIDTH    = 640
$TICK_MS          = 25       # période du timer de jeu
$MAX_DT           = 0.1      # plus grand pas de temps pris en compte (s)

# ------------------------------------------ MONDE (coordonnées logiques 16:10)
$SCW = 960; $SCH = 600; $GND = 450
$BENCHX = 480; $BUSHX = 810

# ---------------------------------------------------------------------- JOUEUR
$PL_SPEED          = 235     # px/s
$PL_EDGE_MARGIN    = 30
$PL_PUNCH_RANGE    = 70
$PL_PUNCH_COOLDOWN = 0.35
$PL_PUNCH_TIME     = 0.2
$PL_BENCH_REACH    = 90      # distance max pour s'allonger
$PL_BUSH_REACH     = 80      # distance max pour se planquer
$PL_FALL_TIME      = 1.2     # durée de la chute (le joueur est à terre et ne peut rien faire)
$PL_FALL_DIST      = 70      # distance à laquelle le joueur atterrit du banc

# ---------------------------------------- RÉPUTATION (points/seconde) ET SCORE
$REP_START = 25; $REP_MAX = 100
$REP_GAIN_BENCH   = 3.0      # allongé sur le banc
$REP_DRAIN_STAND  = 4.0      # debout hors du banc
$REP_DRAIN_HIDDEN = 1.5      # planqué dans le buisson (un peu moins vite que debout)
$REP_DRAIN_SQUAT  = 2.0      # par intrus installé au banc (par seconde)
$SQUAT_LOSE_COUNT = 4        # nombre d'intrus installés au banc en même temps qui provoque la défaite (ils te passent à tabac)
$REP_PUNCH = 4; $REP_DUEL_WIN = 8; $REP_DUEL_LOSE = 8
$REP_BENCH_KNOCK  = 20       # perte de réputation quand un intrus s'installe pendant que tu es allongé et t'éjecte du banc
$MOMO_COUNTS_AS_SEATED = $true   # $true : quand Momo est assis sur le banc, le joueur gagne de la réputation / du respect comme s'il était allongé (où qu'il soit)
$REP_BOOST_TIME   = 5.0      # boost de réputation (défi gagné ou dealer frappé) : durée en secondes
$REP_BOOST_MULT   = 2.0      # pendant le boost, la réputation gagnée sur le banc est multipliée par cette valeur (1.0 = pas de boost)
$SCORE_BENCH_PER_SEC = 5; $SCORE_PUNCH = 50; $SCORE_DUEL_WIN = 100; $SCORE_PATROL = 200

# -------------------------------------------------------------------- VICTOIRE
$WIN_REP       = 100         # réputation (en %, au plus $REP_MAX) à atteindre pour lancer le décompte de victoire
$WIN_HOLD_TIME = 10.0        # durée (s) pendant laquelle il faut la maintenir : la moindre baisse sous $WIN_REP annule le décompte
$WIN_TIME_LIMIT  = 300.0     # 2e condition de victoire : tenir cette durée de partie (s) ; un frero prend alors la relève (300 = 5 minutes)
$WIN_RELIEF_WARN = 10.0      # prévenir le joueur (indicateur en haut au centre + musique de pré-victoire) cette durée (s) avant la relève
$WIN_RELIEF_PAUSE_PATROL = $true   # $true : la relève (victoire aux 5 minutes) est reportée, décompte en pause, tant qu'une patrouille (keufs OU dealers armés : alerte + recherche) est en cours

# -------------------------------------- AMBIANCE (ciel, fenêtres, circulation)
$SKY_DURATION_SEC = $WIN_TIME_LIMIT   # durée de partie (chrono, s) pour aller du début de crépuscule au bleu nuit (le ciel se fige avec le chrono : défis, pause...)
$SKY_REFRESH_SEC  = 0.4               # le ciel est redessiné au plus toutes les 0,4 s (changement invisible, économise du CPU)
# images clés du ciel (T = avancement 0..1 de la partie), interpolées en douceur entre elles :
#   Top / Bot = couleur RGB du haut du ciel / de l'horizon ; Glow = intensité des lueurs orangées (0..1) ;
#   Night = niveau de nuit (0..1) : étoiles, lune, phares des voitures, proportion de fenêtres allumées
$SKY_KEYS = @(
    @{ T = 0.00; Top = @(22, 10, 48);  Bot = @(236, 112, 76); Glow = 0.30; Night = 0.15 },     # début : ciel d'origine du jeu
    @{ T = 0.28; Top = @(48, 14, 78);  Bot = @(255, 118, 38); Glow = 1.00; Night = 0.30 },     # crépuscule à son intensité maximale
    @{ T = 0.55; Top = @(30, 16, 72);  Bot = @(186, 70, 112); Glow = 0.55; Night = 0.55 },     # les lueurs s'estompent (rose / violet)
    @{ T = 0.80; Top = @(10, 14, 46);  Bot = @(34, 58, 128);  Glow = 0.00; Night = 0.90 },     # le bleu nuit s'installe
    @{ T = 1.00; Top = @(6, 9, 32);    Bot = @(20, 38, 94);   Glow = 0.00; Night = 1.00 }      # nuit
)
$SKY_GLOW_RGB = @(255, 150, 60); $SKY_GLOW_ALPHA = 200      # couleur et opacité max. de la lueur à l'horizon
$SKY_GLOW_X = 0.30                                          # position horizontale de la lueur (fraction de la largeur)

# fenêtres des immeubles : une seule fenêtre change d'état à la fois, assez rarement
$LIGHT_EVENT_MIN = 1.2; $LIGHT_EVENT_MAX = 4.0    # délai aléatoire (s) entre deux changements
$LIGHT_FADE_SEC  = 0.5                            # durée de l'allumage / de l'extinction progressif
$LIGHT_LIT_DAY   = 0.25; $LIGHT_LIT_NIGHT = 0.50  # proportion de fenêtres allumées visée au début / en pleine nuit

# circulation : deux voies qui se croisent, mais la perspective n'en montre qu'une en entier : la voie du fond est petite, cachée en bas par un muret central
# et par les voitures de la voie proche (on la devine derrière) ; entre la route et le trottoir : une bande d'herbe
$ROAD_TOP = $GND - 66; $ROAD_BOT = $GND - 20      # haut / bas de la route ; l'herbe va de $ROAD_BOT jusqu'au trottoir ($GND)
$ROAD_MEDIAN_Y = $GND - 48                        # haut du muret central (10 px de haut), entre les deux voies
$CAR_LANE_Y     = @(($GND - 44), ($GND - 24))     # ligne de sol des roues par voie (0 = voie du fond, 1 = voie proche)
$CAR_LANE_SCALE = @(0.75, 1.0)                    # échelle des voitures par voie (profondeur)
$CAR_LANE_SPEED = @(0.85, 1.0)                    # coefficient de vitesse par voie
$CAR_LANE_DIR   = @(-1, 1)                        # sens par voie : -1 = vers la gauche, 1 = vers la droite
$CAR_SPEED_MIN = 80; $CAR_SPEED_MAX = 190         # vitesse de base (px/s)
$CAR_SPAWN_MIN = 1.5; $CAR_SPAWN_MAX = 4.2        # délai aléatoire (s) entre deux véhicules sur une même voie (plus petit = plus de trafic)
$CAR_MIN_GAP   = 45                               # distance minimale (px) entre deux véhicules d'une même voie
# types de véhicules : W largeur, BH hauteur de caisse, CH hauteur d'habitacle, C0/C1 début/fin de l'habitacle (fraction de W depuis l'arrière),
# SR/SF inclinaison de la lunette arrière / du pare-brise, Wt poids de tirage, VMul coefficient de vitesse, Cols couleurs possibles
$CAR_TYPES = @(
    @{ Name = 'citadine';   Kind = 'car'; W = 52;  BH = 13; CH = 12; C0 = 0.14; C1 = 0.82; SR = 3;  SF = 9;  Wt = 3.0; VMul = 1.00; Cols = @('#c0392b', '#2e6fd8', '#e8e8ee', '#f1c40f', '#2a9d8f', '#8e44ad', '#f39c12') },
    @{ Name = 'berline';    Kind = 'car'; W = 66;  BH = 13; CH = 11; C0 = 0.20; C1 = 0.78; SR = 9;  SF = 10; Wt = 3.0; VMul = 1.00; Cols = @('#222831', '#9aa5b1', '#e8e8ee', '#1d3557', '#7b1e2b', '#3d405b') },
    @{ Name = 'suv';        Kind = 'car'; W = 64;  BH = 17; CH = 13; C0 = 0.10; C1 = 0.82; SR = 2;  SF = 9;  Wt = 2.0; VMul = 0.95; Cols = @('#2f3e46', '#e8e8ee', '#52796f', '#6d4c41', '#1b263b') },
    @{ Name = 'sportive';   Kind = 'car'; W = 62;  BH = 10; CH = 9;  C0 = 0.30; C1 = 0.76; SR = 12; SF = 13; Wt = 1.0; VMul = 1.25; Cols = @('#ff2e63', '#ffd166', '#00b4d8', '#f77f00') },
    @{ Name = 'utilitaire'; Kind = 'van'; W = 74;  BH = 26; CH = 0;  C0 = 0;    C1 = 0;    SR = 0;  SF = 0;  Wt = 1.2; VMul = 0.90; Cols = @('#e8e8ee', '#c9ccd1', '#e9c46a') },
    @{ Name = 'bus';        Kind = 'bus'; W = 132; BH = 32; CH = 0;  C0 = 0;    C1 = 0;    SR = 0;  SF = 0;  Wt = 0.6; VMul = 0.70; Cols = @('#e07a1f', '#2a9d8f', '#3a86ff') }
)

# ---------------------------------------------------------------------- INTRUS
$INTR_SPEED_MIN = 90; $INTR_SPEED_MAX = 150; $INTR_PIGEON_SPEED = 70
$INTR_STOP_MIN = 55;  $INTR_STOP_MAX = 235            # distance d'arrêt au banc (intrus qui restent debout)
$INTR_SIT_OFFSET = 45                                 # ceux qui s'assoient ou se perchent
$INTR_DELIVER_STOP_MIN = 60; $INTR_DELIVER_STOP_MAX = 110
$INTR_SPAWN_MARGIN = 50; $INTR_OFFSCREEN_MARGIN = 90
$INTR_FLEE_SPEED = 400
$INTR_KNOCK_REACH = 130                                # un intrus qui prend sa place à moins de cette distance du joueur allongé le frappe (mettre 9999 pour tous)
$INTR_RUN_SPEED = 260                                  # un intrus qui gagne un défi court jusqu'au banc pour le squatter
$INTR_DUEL_CHANCE = 0.3; $INTR_DUEL_TRIGGER_DIST = 190
$INTR_SAY_TIME = 2.2; $INTR_FLEE_SAY_TIME = 1.8
$INTR_SAY_FIRST_DELAY = 5.0; $INTR_SAY_EVERY_MIN = 4.0; $INTR_SAY_EVERY_JITTER = 3.0
$SPAWN_FIRST_DELAY = 4.0; $SPAWN_JITTER = 2.0; $SPAWN_AFTER_PATROL = 3.0
# --- difficulté : 100 = normale. Elle glisse linéairement de DIFF_START à DIFF_END en DIFF_RAMP_SEC secondes, puis reste à DIFF_END.
#     Plus elle est haute, plus il y a d'intrus en même temps ET plus ils arrivent souvent.
$DIFF_START = 85; $DIFF_END = 200; $DIFF_RAMP_SEC = 240
$INTR_MAX_AT_100    = 6        # intrus simultanés à difficulté 100 (proportionnel à la difficulté)
$INTR_MAX_HARD_CAP  = 12       # plafond absolu d'intrus simultanés
$SPAWN_EVERY_AT_100 = 5.0      # délai moyen entre deux arrivées (s) à difficulté 100 ; divisé par difficulté/100
# activités une fois au banc
$ACT_RIDE_AMP = 50;  $ACT_RIDE_SPEED = 1.6            # Kevin
$ACT_PACE_AMP = 35;  $ACT_PACE_SPEED = 1.1            # le voisin
$ACT_PHOTO_EVERY = 2.5; $ACT_PHOTO_JITTER = 2.0; $ACT_PHOTO_FLASH = 0.18   # le touriste
$ACT_PERCH_EVERY = 5.0; $ACT_PERCH_JITTER = 4.0       # le pigeon
# pigeon bombardier : une partie des pigeons obèses ne se pose pas, mais vole jusqu'au-dessus du joueur et lui chie dessus (le buisson protège)
$PIGEON_BOMB_CHANCE = 0.4                              # probabilité qu'un pigeon obèse soit un bombardier
$PIGEON_ALT = 150; $PIGEON_FLY_SPEED = 300             # altitude de vol (px) ; vitesse (le joueur qui court peut le semer)
$PIGEON_AIM_TIME = 0.45; $PIGEON_DROP_FALL = 0.4        # temps de visée (marqueur au sol) ; durée de chute de la fiente : de quoi esquiver en bougeant
$PIGEON_HIT_DIST = 46; $REP_PIGEON_POOP = 10           # rayon d'impact autour du joueur ; malus de réputation
$PIGEON_HIDE_PATIENCE = 5.0; $PIGEON_STAIN_TIME = 6.0  # il abandonne si le joueur reste planqué (s) ; durée de la tache sur le joueur (s)
$PIGEON_SAY = @('Rrrrou... *vise*', 'ROU-ROU (se lâche)', 'Rrrrou (sale bouffon)', '*regard noir de pigeon*')

# catalogue des intrus : N nom affiché, C couleur, Hat couvre-chef, Acc accessoire, Act activité au banc, NoDuel ne propose jamais de défi,
# Hit répliques quand on le frappe (sinon $INTR_HIT_SAY), Say répliques
$INTRUDER_TYPES = @(
    @{ N = 'Kevin (trottinette)'; C = '#ff9f1c'; Hat = 'cap';    Acc = 'scooter'; Act = 'ride';     Say = @('Wesh, c''est ma place !', 'Je filme pour TikTok !', 'Ma trott'' elle a faim.') },
    @{ N = 'Mamie Josette';       C = '#b5838d'; Hat = 'bun';    Acc = 'caddie';  Act = 'sit';      Say = @('Poussez-vous, j''ai mal aux genoux', 'De mon temps on s''asseyait POLIMENT', 'Ça sent quoi, là ?') },
    @{ N = 'Cousin de Dylan';     C = '#2ec4b6'; Hat = 'beanie'; Acc = 'phone';   Act = 'sitback';  Say = @('Frère, tu bouges ?', 'Dylan dit que c''est son banc', 'Wallah c''est le mien.') },
    @{ N = 'Touriste perdu';      C = '#ff6b6b'; Hat = 'cap';    Acc = 'camera';  Act = 'photo';    Say = @('Is this... a monument ?', 'Selfie avec le banc !', 'Where is la Tour Eiffel ?') },
    @{ N = 'Voisin du 4e';        C = '#8ecae6'; Hat = 'none';   Acc = 'clip';    Act = 'pace';     Say = @('J''APPELLE LA MAIRIE !', 'En pyjama et fier de l''être', 'Je vais écrire une pétition.') },
    @{ N = 'Livreur pressé';      C = '#6a994e'; Hat = 'cap';    Acc = 'box';     Act = 'deliver';  Say = @('Livraison pour... un banc ?', 'Vous êtes Gérard ?', 'J''ai 3 minutes de retard.') },
    @{ N = 'Pigeon obèse';        C = '#adb5bd'; Hat = 'none';   Acc = 'pigeon';  Act = 'perch';    NoDuel = $true; Say = @('Rrrrou.', 'ROU-ROU (c''est mon banc)', '*regard noir de pigeon*') },
    @{ N = 'Joggeur';             C = '#43aa8b'; Hat = 'band';   Acc = 'earbuds'; Act = 'stretch';  Say = @('Je suis à 3 min le km !', 'Pardon, je m''étire !', 'Ma montre dit de m''arrêter ici.') },
    @{ N = 'Papi Marcel';         C = '#8d6e63'; Hat = 'beret';  Acc = 'boules';  Act = 'boules';   Say = @('De mon temps on tirait au but.', 'Tu tires ou tu pointes ?', 'Dédé n''a jamais su me battre.') },
    @{ N = 'Influenceuse';        C = '#f15bb5'; Hat = 'hair';   Acc = 'perche';  Act = 'selfie';   NoDuel = $true; Say = @('Salut les loulous, aujourd''hui je squatte un banc !', 'Likez, abonnez-vous !', 'Ce banc va faire un million de vues.') },
    @{ N = 'Chien errant';        C = '#a98467'; Hat = 'none';   Acc = 'dog';     Act = 'sniff';     NoDuel = $true; Hit = @('KAÏ KAÏ KAÏ !', 'GRRR... AÏE !', 'OUINNN !'); Say = @('Wouf.', 'Ouaf ouaf !', '*renifle le banc*') },
    @{ N = 'Rappeur Bluetooth';   C = '#7209b7'; Hat = 'cap';    Acc = 'speaker'; Act = 'rap';       Say = @('Yo yo yo, c''est mon spot !', 'Un, deux... check !', 'Tu veux un clash, frérot ?') }
)
$INTR_HIT_SAY = @('AÏE !', 'OUINNN !', 'OK OK OK !', 'J''vais l''dire à ma maman !', 'La violence c''est pas bien !', 'Pardon chef !')

# ----------------------------------------------------------------------- DÉFIS
$DUEL_FIRST_COOLDOWN = 10.0; $DUEL_COOLDOWN = 15.0; $DUEL_RESULT_TIME = 1.3
$DUEL_REFUSE_FACTOR = 0.5      # refuser un défi = cette part de la perte de réputation d'une défaite (0.5 = demi-défaite)
$INTR_UNTOUCHABLE_TIME = 5.0   # l'intrus dont tu perds le défi est intouchable pendant cette durée (s) : impossible de le frapper (0 = désactivé)
$INTR_UNTOUCHABLE_ON_REFUSE = $true   # $true : refuser un défi (demi-défaite) rend aussi l'intrus intouchable
$DUEL_FREEZE_WORLD = $true     # pendant un défi (battle de rap comprise) tout est figé : intrus, patrouilles, apparitions, chrono de partie, décompte de victoire
$DUEL_TIME = @{ pfc = 4.0; puits = 4.5; reflex = 1.5; spam = 3.5 }    # temps imparti (s)
$DUEL_SPAM_PRESSES = 14
$DUEL_KINDS = @('pfc', 'puits', 'reflex', 'spam')
$DUEL_CHOICES_CLASSIC = @('Pierre', 'Feuille', 'Ciseaux')
$DUEL_CHOICES_PUITS   = @('Pierre', 'Feuille', 'Ciseaux', 'Puits')
$DUEL_REFLEX_KEYS     = @('F', 'J', 'K', 'L', 'G', 'H')

# qui bat quoi (pierre-feuille-ciseaux[-puits]) ; titre + sous-titre affichés dans le cadre de chaque défi
$DUEL_BEATS = @{ 'Pierre' = @('Ciseaux'); 'Feuille' = @('Pierre', 'Puits'); 'Ciseaux' = @('Feuille'); 'Puits' = @('Pierre', 'Ciseaux') }
$DUEL_INFO = @{
    pfc    = @('PIERRE-FEUILLE-CISEAUX', '« On se la joue, ou t''as peur ? »')
    puits  = @('PIERRE-FEUILLE-CISEAUX-PUITS', 'Ouais gros ! On joue ou quoi ?')
    reflex = @('RÉFLEXE', 'Appuie sur la bonne touche avant qu''il te calcule !')
    spam   = @('BRAS DE FER', 'Martèle ESPACE comme si ta réputation en dépendait !')
    rap    = @('BATTLE DE RAP', 'Suis le rythme et appuie sur la bonne touche !')
}

# --------------------------------------------------------- DEALER (bonus rare)
$DEALER_FIRST_MIN = 50; $DEALER_FIRST_MAX = 90         # délai avant la 1re apparition (s)
$DEALER_EVERY_MIN = 80; $DEALER_EVERY_MAX = 160        # délai entre deux apparitions (s)
$DEALER_SPEED = 90; $DEALER_STAY = 12.0                # vitesse de marche ; durée d'attente avant de repartir (s)
$DEALER_STOP_MIN = 130; $DEALER_STOP_MAX = 230         # distance d'arrêt par rapport au banc
$DEALER_SCORE = 2000; $DEALER_REP = 8                  # gain de respect (score) ; gain de réputation

# ---------- NOUVEAUX INTRUS (mêmes règles que les autres + leur particularité)
$INTR_JOG_SPEED = 290                                  # le joggeur arrive en courant
$INTR_DOG_SPEED = 130                                  # le chien trotte
$ACT_STRETCH_SPEED = 2.4                               # joggeur : vitesse des étirements
$ACT_SELFIE_EVERY = 1.2; $ACT_SELFIE_JITTER = 1.0      # influenceuse : un selfie toutes les ~1,7 s (le touriste : ~3,5 s)
$ACT_BOULES_EVERY = 3.0; $ACT_BOULES_JITTER = 2.0      # papi Marcel : « TING ! » des boules qu'il astique
$ACT_DOG_EVERY = 3.5; $ACT_DOG_JITTER = 2.5   # chien : renifle le banc, puis lève la patte
$ACT_DOG_PEE_TIME = 1.1; $ACT_DOG_PEE_MAX = 5.0   # durée du pipi (s) : celle du son DogPee si elle est connue (plafonnée à PEE_MAX), sinon PEE_TIME
$script:DogPeeSfxOn = $false                      # le son du pipi est en cours (à couper dès que plus aucun chien ne pisse)
$ACT_RAP_BEAT = 0.6; $SHAKE_RAP = 0.08                 # rappeur : durée d'un temps (s) ; l'écran vibre à chaque temps
# battle de rap (défi imposé par le rappeur) : des notes défilent vers un cercle, appuie sur la bonne touche quand elles y passent
$DUEL_RAP_NOTES = 8; $DUEL_RAP_NEED = 5                # nombre de notes ; nombre de notes à réussir pour gagner
$DUEL_RAP_FIRST = 1.3; $DUEL_RAP_GAP = 0.7             # arrivée de la 1re note (s) ; écart entre deux notes (s)
$DUEL_RAP_WINDOW = 0.28; $DUEL_RAP_SPEED = 260         # tolérance de timing (± s) ; vitesse de défilement (px/s)
$DUEL_RAP_KEYS = @('F', 'J', 'K', 'L')

# -------------------------- MAMAN À POUSSETTE (innocente : la frapper = HONTE)
$MOM_FIRST_MIN = 40; $MOM_FIRST_MAX = 70               # délai avant la 1re apparition (s)
$MOM_EVERY_MIN = 70; $MOM_EVERY_MAX = 130              # délai entre deux apparitions (s)
$MOM_SPEED = 38; $MOM_FLEE_SPEED = 150                 # elle traîne le pas ; elle file si elle est frappée ou si la patrouille arrive
$MOM_SHUSH_DIST = 260                                  # distance à laquelle elle te fait « chhhut »
$MOM_REP_PUNCH = 25                                    # malus de réputation si tu la frappes (elle ne compte pas parmi les intrus du banc)
$MOM_NOISE_DIST = 170; $MOM_NOISE_REP = 8              # bras de fer (martèlement d'ESPACE) près d'elle : le bébé s'agite (une fois par défi)
# issue d'un défi (gagné, perdu ou refusé) à moins de $MOM_DUEL_DIST de la maman : le bébé se réveille et pleure, elle fonce sur toi, te frappe, puis file
$MOM_DUEL_DIST = 220                                   # distance maman / joueur sous laquelle l'issue d'un défi réveille le bébé
$MOM_ANGRY_SPEED = 330                                 # vitesse à laquelle elle fonce sur toi
$MOM_SLAP_DIST = 55; $MOM_SLAP_TIME = 0.35             # distance à laquelle elle te frappe ; durée du coup (elle reste sur place)
$MOM_SLAP_REP = 15                                     # perte de réputation du coup (tu tombes comme lorsqu'un intrus t'éjecte du banc)
$MOM_ESCAPE_SPEED = 380                                # vitesse de sa fuite après le coup

# ---- PAPA À POUSSETTE (bonus : poussette pleine d'AK-47, le frapper rapporte)
$DAD_FIRST_MIN = 50; $DAD_FIRST_MAX = 90               # délai avant la 1re apparition (s)
$DAD_EVERY_MIN = 90; $DAD_EVERY_MAX = 160              # délai entre deux apparitions (s)
$DAD_SPEED = 32; $DAD_FLEE_SPEED = 130                 # il traîne la patte ; il file s'il est frappé ou si une patrouille arrive
$DAD_SAY_DIST = 240                                    # distance à laquelle il te lâche une réplique
$DAD_REP = 15; $DAD_SCORE = 750                        # bonus de réputation et de respect quand tu le frappes (+ boost de réputation)
$DAD_SAY = @('Chut, le petit fait sa sieste.', 'Y a que des jouets là-dedans.', 'Touche pas à la poussette, frérot.', 'Je promène bébé, héhé.')

# -------------------------------------------- GÉRARD ET SON COLIS (bonus rare)
$GERARD_FIRST_MIN = 70; $GERARD_FIRST_MAX = 120        # délai avant la 1re apparition (s)
$GERARD_EVERY_MIN = 100; $GERARD_EVERY_MAX = 200       # délai entre deux apparitions (s)
$GERARD_SPEED = 130; $GERARD_STAY = 9.0                # vitesse de marche ; durée d'attente avec le colis (s)
$GERARD_STOP_MIN = 70; $GERARD_STOP_MAX = 110          # distance d'arrêt par rapport au banc
$GERARD_REACH = 130; $GERARD_SCORE = 1000              # [ENTRÉE] réceptionne à cette distance max (même allongé) ; bonus de respect (+ boost de réputation)

# -------------------------------------------------------- LE POTO MOMO (allié)
$MOMO_FIRST_MIN = 60; $MOMO_FIRST_MAX = 110            # délai avant la 1re apparition (s)
$MOMO_EVERY_MIN = 90; $MOMO_EVERY_MAX = 170            # délai entre deux apparitions (s)
$MOMO_SPEED = 170; $MOMO_SIT_OFFSET = 50               # vitesse de marche ; place sur le banc (distance du centre)
$MOMO_STAY = 9.0; $MOMO_CHASE_DELAY = 1.5              # durée de sa présence (s) ; délai avant qu'il chasse un intrus
$MOMO_CHASE_MIN_PROGRESS = 0.7                         # Momo ne chasse un intrus en marche que s'il a parcouru au moins cette part du trajet vers le banc (0 = n'importe où, 1 = seulement à l'arrivée)
$MOMO_CHASE_MAX = 3                                    # nombre max d'intrus que Momo peut chasser par apparition

# ----------------------------------------- ADOS EN SCOOTER (ambiance + danger)
$SCOOTER_FIRST_MIN = 25; $SCOOTER_FIRST_MAX = 45       # délai avant le 1er passage (s)
$SCOOTER_EVERY_MIN = 35; $SCOOTER_EVERY_MAX = 70       # délai entre deux passages (s)
$SCOOTER_WARN_TIME = 1.6; $SCOOTER_SPEED = 680         # avertissement (moteurs + flèches) ; vitesse de passage (px/s)
$SCOOTER_HIT_DIST = 48; $REP_SCOOTER_KNOCK = 12        # debout sur leur trajectoire = renversé ; perte de réputation
$SCOOTER_FX_EVERY = 0.3                                # une pétarade (texte) tous les x secondes pendant le passage
$SCOOTER_FX_WORDS = @('BRRRR !', 'BRAP BRAP !', 'BRRRR !')

# ----------------------------------------------------------------------- KEUFS
$COP_FIRST_DELAY = 25; $COP_WARN_TIME = 3.4; $COP_SPEED = 215; $COP_GAP = 55
$COP_START_X = -60; $COP_SPOT_X = 20; $COP_EXIT_MARGIN = 130
$COP_EVERY_START = 28; $COP_EVERY_MIN = 12; $COP_EVERY_RAMP_SEC = 18; $COP_EVERY_JITTER = 8

# ------------------------------- DEALERS ARMÉS (AK-47) : 2e type de patrouille
$GANG_FIRST_AFTER = 75       # temps de jeu minimum avant la 1re patrouille de dealers (s)
$GANG_CHANCE      = 0.3      # ensuite, probabilité qu'une patrouille soit celle des dealers (sinon : keufs)
$GANG_WARN_TIME   = 3.4; $GANG_SPEED = 200
# bulle des keufs / dealers armés pendant la recherche : une seule bulle par patrouille, au-dessus du meneur,
# affichée de $PATROL_SAY_FROM à $PATROL_SAY_TO de la largeur de l'écran (fractions de la traversée : 1/3 -> 2/3)
$PATROL_SAY_FROM = 1.0 / 3.0; $PATROL_SAY_TO = 2.0 / 3.0
$COP_SAY  = @('Police ! On cherche un suspect !', 'Il est où l''autre ?', 'Il a dû s''planquer.', 'Y''avait pas un mec louche ?', 'Merde, il est ou ?', 'Contrôle de routine !', 'On a reçu un appel !')
$GANG_SAY = @('Où il est l''boloss ?', 'Montre-toi, batard !', 'Y doit pas êtt'' loin', 'Y nous doit d''l'' oseille !', 'P''tain l''est ou ?', 'On va lui apprendre.', 'C''est not'' quartier ici !')

# --------------------------------------------------------------------- DÉFAITE
$DEAD_COP_SPEED = 520; $DEAD_COP_SIDE = 30; $DEAD_GRAB_TIMEOUT = 2.5
$DEAD_ATK_SPACING = 26; $DEAD_SIT_LEAD = 1.0          # écart entre assaillants d'un même côté ; le dealer s'assoit au banc X s avant la fin
$DEAD_DRAG_SPEED = 250; $DEAD_OFFSCREEN_MARGIN = 90; $DEAD_OFFSCREEN_TIME = 3.8; $DEAD_FX_EVERY = 0.28
$DEAD_FX_WORDS  = @('PAF !', 'BAM !', 'AÏE !', 'CLAC !', 'OUILLE !', 'NOON !', 'POW !', 'STOP !', 'PITIÉ !')     # onomatopées de la baston hors-champ
$DEAD_FX_COLORS = @('#ff5252', '#ffd23f', '#ffffff')

# ---------------------------------------------------------------------- EFFETS
$SMOKE_EVERY = 0.14; $SMOKE_MAX = 70; $SMOKE_LIFE = 2.2; $SMOKE_ALPHA = 150; $SMOKE_GROWTH = 5
$FX_RISE_SPEED = 18; $BANNER_TIME = 3.0
$SHAKE_KNOCK = 0.3; $SHAKE_PUNCH = 0.15; $SHAKE_DUEL_LOSS = 0.25; $SHAKE_DEFEAT = 0.3; $SHAKE_OFFSCREEN = 0.12

# ==========================================================================
#  FIN DES RÉGLAGES
# ==========================================================================

# ==========================================================================
#  OUTILS  -  variables d'exécution, pinceaux / stylos en cache, fonctions utilitaires
# ==========================================================================
$VS = 1.0; $WINW = $SCW; $WINH = $SCH      # échelle et taille réelle, calculées à la création de la fenêtre
$Rnd = New-Object System.Random
$BrC = @{}; $PnC = @{}                      # caches de pinceaux / stylos
# flèche jaune « PLANQUE-TOI ICI » au-dessus du buisson (précalculée)
$BUSH_ARROW = [System.Drawing.PointF[]]@([System.Drawing.PointF]::new(($BUSHX - 14), ($GND - 130)), [System.Drawing.PointF]::new(($BUSHX + 14), ($GND - 130)), [System.Drawing.PointF]::new($BUSHX, ($GND - 106)))

$gu = [System.Drawing.GraphicsUnit]::Pixel  # polices en pixels : indépendantes du DPI
$fXs = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Regular, $gu)
$fSm = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Regular, $gu)
$fMd = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold, $gu)
$fIt = New-Object System.Drawing.Font('Segoe UI', 21, [System.Drawing.FontStyle]::Italic, $gu)
$fLg = New-Object System.Drawing.Font('Impact', 35, [System.Drawing.FontStyle]::Regular, $gu)
$fXl = New-Object System.Drawing.Font('Impact', 72, [System.Drawing.FontStyle]::Regular, $gu)
$sfC = New-Object System.Drawing.StringFormat
$sfC.Alignment = 'Center'; $sfC.LineAlignment = 'Center'

# ------------------------------------------------------- Fonctions utilitaires
# Br = pinceau plein, Pn = stylo : créés une seule fois par couleur / opacité (/ épaisseur), puis réutilisés à chaque image
#   Br '#rrggbb' [opacité 0-255]        Pn '#rrggbb' [épaisseur] [opacité 0-255]
function Br($hex, $a = 255) {
    $k = "$hex|$a"
    if (-not $BrC.ContainsKey($k)) {
        $c = [System.Drawing.ColorTranslator]::FromHtml($hex)
        $BrC[$k] = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb([int]$a, $c.R, $c.G, $c.B))
    }
    return $BrC[$k]
}
function Pn($hex, $w = 2, $a = 255) {
    $k = "$hex|$w|$a"
    if (-not $PnC.ContainsKey($k)) {
        $c = [System.Drawing.ColorTranslator]::FromHtml($hex)
        $PnC[$k] = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb([int]$a, $c.R, $c.G, $c.B)), ([single]$w)
    }
    return $PnC[$k]
}
# NB : tout en [double], sinon [math]::Min(1, 0.5) choisit la surcharge entière et renvoie 0 (volumes à 0 / positions tronquées)
function Clamp($v, $lo, $hi) { return [math]::Max([double]$lo, [math]::Min([double]$hi, [double]$v)) }
function Rand-Range($a, $b) { return [double]($a + $Rnd.NextDouble() * ($b - $a)) }
function Dir-To($from, $to) { if ($to -ge $from) { return 1 } else { return -1 } }      # sens (+1 / -1) de $from vers $to
function Held-Any($names) { foreach ($n in $names) { if ($ST.Held[$n]) { return $true } }; return $false }
# texte centré dans le rectangle (x, y, largeur, hauteur)
function Draw-Text($gx, [string]$s, $font, $brush, $x, $y, $w, $h) {
    $gx.DrawString($s, $font, $brush, [System.Drawing.RectangleF]::new([single]$x, [single]$y, [single]$w, [single]$h), $sfC)
}

# ==========================================================================
#  SONS  -  lecteurs MP3, musiques (une par mode de jeu), bruitages
# ==========================================================================
# Même principe que NyanShooter : tous les MediaPlayer sont créés et ouverts une fois au démarrage,
# puis le jeu ne fait plus que les piloter depuis la boucle du timer (jamais avant que la fenêtre tourne).
$script:MusicMode = ''        # mode de jeu pour lequel la musique est calée : Menu | Play | Pause | Over | ''
$script:MusicCur  = $null     # musique en cours (clé de $SOUNDS), pour l'affichage
$script:PausedSfx = @()
$SND_MISSING = New-Object System.Collections.ArrayList
$clockAudio = [Diagnostics.Stopwatch]::StartNew()

# Les musiques repartent au début quand elles se terminent (lecture en boucle)
$ON_MUSIC_ENDED = { param($sender, $ev) try { $sender.Position = [TimeSpan]::Zero; $sender.Play() } catch { } }

# Bruitages en boucle (sirène, recherche) : relancés tant que le jeu ne les a pas arrêtés
# (le test évite qu'une fin de lecture "en retard" relance le son après son arrêt)
$ON_SFX_ENDED = {
    param($sender, $ev)
    try {
        foreach ($s in $Sfx.Values) {
            if ($s.Loop -and $s.Active -and ($s.Pool -contains $sender)) { $sender.Position = [TimeSpan]::Zero; $sender.Play(); break }
        }
    } catch { }
}
$ON_SND_FAILED = { param($sender, $ev) $ST.Err = 'Lecture MP3 impossible : ' + $ev.ErrorException.Message }

function Get-Vol($cat) { return [double](Clamp ([double]$SND_VOL[$cat]) 0 1) }



# Pistes de musique (un seul lecteur chacune) : Start | Resume | Pause | Stop
$Music = @{}      # nom -> MediaPlayer (un seul lecteur par musique)
$Sfx   = @{}      # nom -> @{ Pool; Idx; Starts; Cat; Cd; Loop; T0; Active }

function Get-SoundCategory([string]$name) {
    if ($name -like 'Music*') { return 'Music' }
    if ($SND_PLAYER -contains $name) { return 'Player' }
    return 'Sfx'
}
# ouvre un lecteur sur $uri (volume de sa catégorie) ; $onEnded = gestionnaire de fin de lecture (boucle) ou $null
function New-SoundPlayer([uri]$uri, [double]$volume, $onEnded) {
    $mp = New-Object System.Windows.Media.MediaPlayer
    $mp.Volume = $volume
    $mp.add_MediaFailed($ON_SND_FAILED)
    if ($onEnded) { $mp.add_MediaEnded($onEnded) }
    $mp.Open($uri)
    return $mp
}
# charge tous les sons de $SOUNDS : un fichier absent = pas de son (avertissement console) ; une musique = 1 lecteur, un bruitage = $SND_POOL lecteurs
function Initialize-Sounds {
    foreach ($name in @($SOUNDS.Keys)) {
        $path = [string]$SOUNDS[$name]
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        if (-not [IO.Path]::IsPathRooted($path) -and $SCRIPT_DIR) { $path = Join-Path $SCRIPT_DIR $path }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            Write-Warning "Son introuvable ($name) : $path"
            [void]$SND_MISSING.Add($name)
            continue
        }
        try {
            $uri = [System.Uri]::new([IO.Path]::GetFullPath($path))
            $cat = Get-SoundCategory $name
            $vol = Get-Vol $cat
            if ($cat -eq 'Music') {
                $Music[$name] = New-SoundPlayer $uri $vol $ON_MUSIC_ENDED
            } else {
                $isLoop = [bool]($SND_LOOP -contains $name)
                $count  = if ($isLoop) { 1 } elseif ($SND_POOL.ContainsKey($name)) { [math]::Max(1, [int]$SND_POOL[$name]) } else { 1 }
                $pool   = @(for ($k = 0; $k -lt $count; $k++) { New-SoundPlayer $uri $vol $(if ($isLoop) { $ON_SFX_ENDED }) })
                $cd     = if ($SND_COOLDOWN.ContainsKey($name)) { [double]$SND_COOLDOWN[$name] } else { 0.0 }
                $starts = [double[]]::new($pool.Count)
                for ($k = 0; $k -lt $starts.Count; $k++) { $starts[$k] = -100.0 }
                $Sfx[$name] = @{ Pool = $pool; Idx = 0; Starts = $starts; Cat = $cat; Cd = $cd; Loop = $isLoop; T0 = -100.0; Active = $false }
            }
        } catch {
            Write-Warning "Son non chargé ($name) : $_"
            [void]$SND_MISSING.Add($name)
        }
    }
    Write-Host ("Sons : {0} chargé(s) sur {1} - dossier : {2}" -f ($Music.Count + $Sfx.Count), $SOUNDS.Count, [IO.Path]::GetFullPath($RDIR))
}
Initialize-Sounds

function Invoke-Track([string]$Name, [string]$Action) {
    $mp = $Music[$Name]
    if (-not $mp) { return }
    try {
        switch ($Action) {
            'Start'  { $mp.Stop(); $mp.Position = [TimeSpan]::Zero; $mp.Play() }
            'Resume' { $mp.Play() }
            'Pause'  { $mp.Pause() }
            'Stop'   { $mp.Stop() }
        }
    } catch { }
}

# Mode de jeu -> musique : Menu = écran de démarrage | Play = musique de jeu | Hold = décompte de victoire (musique finale)
# | Pause = musique de pause | Win = écran de victoire (musique dédiée ; à défaut, la finale continue) | Over = game over | arrestation = silence
# Chaque piste est dans un état : Run (elle joue) | Paused (suspendue, elle reprendra où elle en était) | Off (arrêtée).
# La musique de jeu est suspendue (et non arrêtée) pendant la pause et pendant le décompte de victoire.
$MUSIC_TRACKS = @('MusicTitle', 'MusicGame', 'MusicFinale', 'MusicWin', 'MusicPause', 'MusicGameOver')
$script:MusicState = @{}
foreach ($mt in $MUSIC_TRACKS) { $script:MusicState[$mt] = 'Off' }
Remove-Variable mt -ErrorAction SilentlyContinue
$script:PauseFrom = 'Play'    # mode d'où l'on est entré en pause (Play ou Hold) : détermine quelle musique reprendra

function Get-MusicTargets([string]$mode) {
    $t = @{}
    foreach ($k in $MUSIC_TRACKS) { $t[$k] = 'Off' }
    $hasFinale = $Music.ContainsKey('MusicFinale')       # sans fichier finale, la musique de jeu continue pendant le décompte
    switch ($mode) {
        'Menu'  { $t['MusicTitle'] = 'Run' }
        'Play'  { $t['MusicGame'] = 'Run' }
        'Hold'  { if ($hasFinale) { $t['MusicGame'] = 'Paused'; $t['MusicFinale'] = 'Run' } else { $t['MusicGame'] = 'Run' } }
        'Pause' {
            $t['MusicPause'] = 'Run'; $t['MusicGame'] = 'Paused'
            if ($script:PauseFrom -eq 'Hold' -and $hasFinale) { $t['MusicFinale'] = 'Paused' }
        }
        'Win'   { if ($Music.ContainsKey('MusicWin')) { $t['MusicWin'] = 'Run' } elseif ($hasFinale) { $t['MusicFinale'] = 'Run' } else { $t['MusicGame'] = 'Run' } }
        'Over'  { $t['MusicGameOver'] = 'Run' }
    }
    return $t
}

function Update-Music {
    $mode = switch ($ST.Mode) {
        'Menu' { 'Menu' }
        'Play' { if ($ST.Paused) { 'Pause' } elseif ($ST.WinOn -or $ST.ReliefOn) { 'Hold' } else { 'Play' } }
        'Win'  { 'Win' }
        'Over' { 'Over' }
        default { '' }
    }
    $prev = $script:MusicMode
    if ($mode -eq $prev) { return }
    if ($mode -eq 'Pause' -and ($prev -eq 'Play' -or $prev -eq 'Hold')) { $script:PauseFrom = $prev }
    $script:MusicMode = $mode
    $target = Get-MusicTargets $mode
    foreach ($k in $MUSIC_TRACKS) {
        $from = [string]$script:MusicState[$k]; $to = [string]$target[$k]
        if ($to -eq 'Paused' -and $from -eq 'Off') { $to = 'Off' }      # rien à suspendre si la piste ne jouait pas
        if ($from -eq $to) { continue }
        if ($to -eq 'Run') { Invoke-Track $k $(if ($from -eq 'Paused') { 'Resume' } else { 'Start' }) }
        elseif ($to -eq 'Paused') { Invoke-Track $k 'Pause' }
        else { Invoke-Track $k 'Stop' }
        $script:MusicState[$k] = $to
    }
    $script:MusicCur = $null
    foreach ($k in $MUSIC_TRACKS) { if ($script:MusicState[$k] -eq 'Run') { $script:MusicCur = $k } }
}

# bruitages
function Play-Sfx($name) {
    $s = $Sfx[$name]
    if ($null -eq $s) { return }
    $now = $clockAudio.Elapsed.TotalSeconds
    if (($now - $s.T0) -lt $s.Cd) { return }
    $s.T0 = $now
    try {
        $k = $s.Idx
        $s.Idx = ($k + 1) % $s.Pool.Count
        $mp = $s.Pool[$k]
        $mp.Stop()
        $mp.Position = [TimeSpan]::Zero
        $mp.Play()
        $s.Starts[$k] = $now
        $s.Active = $s.Loop
    } catch { }
}
function Stop-Sfx($name) {
    $s = $Sfx[$name]
    if ($null -eq $s) { return }
    $s.Active = $false
    foreach ($mp in $s.Pool) { try { $mp.Stop() } catch { } }
    for ($i = 0; $i -lt $s.Starts.Count; $i++) { $s.Starts[$i] = -100.0 }
}
function Stop-AllSfx { foreach ($k in @($Sfx.Keys)) { Stop-Sfx $k } }
function Duel-Sound($r) { if ($r -eq 'win') { Play-Sfx 'DefiWin' } else { Play-Sfx 'DefiLose' } }

# pause : les bruitages en cours sont suspendus (ils reprennent à la reprise) ; la musique suit via Update-Music
function Set-Paused($v) {
    $ST.Paused = $v
    $now = $clockAudio.Elapsed.TotalSeconds
    if ($v) {
        $script:PausedSfx = @()
        foreach ($k in @($Sfx.Keys)) {
            $s = $Sfx[$k]
            for ($i = 0; $i -lt $s.Pool.Count; $i++) {
                $mp = $s.Pool[$i]
                $dur = if ($mp.NaturalDuration.HasTimeSpan) { $mp.NaturalDuration.TimeSpan.TotalSeconds } else { 0.0 }
                if (($s.Active -and $s.Loop) -or (($now - $s.Starts[$i]) -lt $dur)) {
                    try { $mp.Pause(); $script:PausedSfx += , @($k, $i) } catch { }
                }
            }
        }
    } else {
        foreach ($e in $script:PausedSfx) { try { $Sfx[$e[0]].Pool[$e[1]].Play() } catch { } }
        $script:PausedSfx = @()
    }
}

function Close-Audio {
    foreach ($k in @($Music.Keys)) { try { $Music[$k].Stop(); $Music[$k].Close() } catch { } }
    foreach ($k in @($Sfx.Keys)) { foreach ($mp in $Sfx[$k].Pool) { try { $mp.Stop(); $mp.Close() } catch { } } }
}
function Music-Label {
    if ($Music.Count -eq 0 -and $Sfx.Count -eq 0) { return "Aucun son chargé : voir la console ($RDIR)" }
    $t = ''
    if ($script:MusicCur -and $Music[$script:MusicCur]) { $t = 'Arrête de lire et joue, gros batard !' }
    if ($SND_MISSING.Count -gt 0) { $t = ($t + "   ($($SND_MISSING.Count) son(s) introuvable(s) : voir la console)").Trim() }
    return $t
}

# ==========================================================================
#  ÉTAT DE LA PARTIE  -  $ST (partie), $AMB (ambiance), Reset-Game
# ==========================================================================
$ST = @{
    Mode = 'Menu'; Time = 0.0; Held = @{}; Best = 0; Err = ''
    Intr  = New-Object System.Collections.ArrayList
    Smoke = New-Object System.Collections.ArrayList
    Fx    = New-Object System.Collections.ArrayList
    Drops = New-Object System.Collections.ArrayList      # fientes de pigeon en chute
}

# état de l'ambiance : ciel dynamique, fenêtres qui s'allument / s'éteignent, circulation (rien de tout ça n'influence le jeu)
$AMB = @{
    Dirty = $true; SkyAt = -999.0; Night = 0.15; WinT = 1.0; LitCount = 0
    Wins  = New-Object System.Collections.ArrayList      # fenêtres : X, Y, On (état visé), Lvl (0..1), Tr (en transition)
    Tr    = New-Object System.Collections.ArrayList      # fenêtres en cours d'allumage / d'extinction
    Stars = New-Object System.Collections.ArrayList
    Cars  = New-Object System.Collections.ArrayList
    CarT  = @(1.0, 2.0)
}

function Reset-Game {
    # joueur
    $ST.Rep = [double]$REP_START; $ST.Score = 0.0; $ST.Elapsed = 0.0
    $ST.PX = [double]$BENCHX; $ST.PState = 'Bench'; $ST.Face = 1; $ST.Ph = 0.0
    $ST.PunchT = 0.0; $ST.PunchCd = 0.0; $ST.Moving = $false; $ST.MoveLock = $false
    $ST.RepBoostT = 0.0; $ST.PoopT = 0.0
    # listes d'objets
    $ST.Intr.Clear(); $ST.Smoke.Clear(); $ST.Fx.Clear(); $ST.Drops.Clear()
    # défis, intrus, patrouille
    $ST.Duel = $null; $ST.DuelCd = $DUEL_FIRST_COOLDOWN; $ST.SpawnT = $SPAWN_FIRST_DELAY
    $ST.Patrol = @{ State = 'Idle'; T = [double]$COP_FIRST_DELAY; X = [double]$COP_START_X; Kind = 'Cop' }
    # affichage / fin de partie
    $ST.Banner = ''; $ST.BannerT = 0.0; $ST.Shake = 0.0; $ST.SmokeT = 0.0
    $ST.Paused = $false; $ST.Dead = $null; $ST.BenchDealer = $false
    # victoire : décompte de réputation (actif / secondes restantes), relève des 5 minutes, instant de la victoire
    $ST.WinOn = $false; $ST.ReliefOn = $false; $ST.ReliefHeld = $false; $ST.WinKind = 'rep'
    $ST.WinT = [double]$WIN_HOLD_TIME; $ST.WinAt = 0.0
    # personnages occasionnels : $null = absent ; *T = délai avant la prochaine apparition
    $ST.Dealer  = $null; $ST.DealerT  = Rand-Range $DEALER_FIRST_MIN $DEALER_FIRST_MAX
    $ST.Mom     = $null; $ST.MomT     = Rand-Range $MOM_FIRST_MIN $MOM_FIRST_MAX
    $ST.Dad     = $null; $ST.DadT     = Rand-Range $DAD_FIRST_MIN $DAD_FIRST_MAX
    $ST.Gerard  = $null; $ST.GerardT  = Rand-Range $GERARD_FIRST_MIN $GERARD_FIRST_MAX
    $ST.Momo    = $null; $ST.MomoT    = Rand-Range $MOMO_FIRST_MIN $MOMO_FIRST_MAX
    $ST.Scooter = $null; $ST.ScooterT = Rand-Range $SCOOTER_FIRST_MIN $SCOOTER_FIRST_MAX
    Reset-Ambient
}

# difficulté courante (100 = normale) : glisse de DIFF_START à DIFF_END avec le temps de jeu
function Get-Difficulty {
    $f = Clamp ($ST.Elapsed / [math]::Max(1.0, [double]$DIFF_RAMP_SEC)) 0 1
    return [double]($DIFF_START + ($DIFF_END - $DIFF_START) * $f)
}
function Set-Banner($t) { $ST.Banner = $t; $ST.BannerT = $BANNER_TIME }
# boost temporaire de réputation : (re)lance le compteur à sa durée maximale (pas de cumul)
function Start-RepBoost {
    $ST.RepBoostT = [double]$REP_BOOST_TIME
    Add-Fx ('BOOST ×{0:0.#}' -f $REP_BOOST_MULT) $ST.PX ($GND - 165) 1.4 '#00e5ff'
}
function Add-Fx($txt, $x, $y, $life, $hex) {
    [void]$ST.Fx.Add(@{ Txt = $txt; X = [double]$x; Y = [double]$y; Life = [double]$life; Col = $hex })
}

# ==========================================================================
#  LOGIQUE DU JEU  -  intrus, défis, joueur, défaite, patrouilles, personnages occasionnels, victoire
# ==========================================================================

# ------------------------------------------------------------------ Intrus

# ---- Outils communs aux personnages (intrus, dealer, maman, papa, Gérard, Momo, scooters)
# Côté d'entrée aléatoire : abscisse de départ (hors écran) et sens de marche
function Get-SpawnSide {
    $fromLeft = ($Rnd.Next(0, 2) -eq 0)
    return @{
        FromLeft = $fromLeft
        X        = [double]$(if ($fromLeft) { -$INTR_SPAWN_MARGIN } else { $SCW + $INTR_SPAWN_MARGIN })
        Dir      = $(if ($fromLeft) { 1 } else { -1 })
    }
}
function Test-OffScreen($x, $margin = $INTR_OFFSCREEN_MARGIN) { return ($x -lt -$margin -or $x -gt ($SCW + $margin)) }
# $true quand un personnage qui marche vers $o.TargetX (dans le sens $o.Dir) l'a atteint
function Test-Reached($o) { return (($o.Dir -gt 0 -and $o.X -ge $o.TargetX) -or ($o.Dir -lt 0 -and $o.X -le $o.TargetX)) }
function Get-ExitDir($x)  { if ($x -lt $BENCHX) { return -1 } else { return 1 } }      # repart du côté du banc où il se trouve
function Get-PanicDir($x) { return (Dir-To ($SCW / 2) $x) }                           # fuit vers le bord de l'écran le plus proche
function Set-Bubble($o, [string]$text, [double]$time) { $o.Bub = $text; $o.BubT = $time }
# le personnage part en lançant une dernière réplique ($state : 'Leave' pour les personnages spéciaux, 'Flee' pour les intrus)
function Send-Away($o, [string]$text, [int]$dir, [string]$state = 'Leave') {
    $o.State = $state; $o.FleeDir = $dir
    Set-Bubble $o $text $INTR_FLEE_SAY_TIME
}
function Make-Flee($i, $text, $dir) { Send-Away $i $text $dir 'Flee' }
# animation de marche (vitesse de phase $phaseSpeed) et décompte de la bulle de dialogue
function Tick-Actor($o, $dt, $phaseSpeed) {
    $o.Ph += $dt * $phaseSpeed
    if ($o.BubT -gt 0) { $o.BubT -= $dt }
}
# Personnage occasionnel absent : décompte le délai avant sa prochaine apparition (gelé pendant une patrouille) ; $true = il doit apparaître
function Test-SpawnDue([string]$timerKey, $dt) {
    if ($ST.Patrol.State -ne 'Idle') { return $false }
    $ST[$timerKey] -= $dt
    return ($ST[$timerKey] -le 0)
}
# Action périodique d'un intrus installé ($o.ActT) : $true quand elle se déclenche ; le délai suivant est tiré ($every + aléa jusqu'à $jitter)
function Test-ActionDue($o, $dt, $every, $jitter) {
    $o.ActT -= $dt
    if ($o.ActT -gt 0) { return $false }
    $o.ActT = $every + $Rnd.NextDouble() * $jitter
    return $true
}
# va-et-vient autour de $o.Base (Kevin en trottinette, le voisin qui fait les cent pas)
function Move-Pacing($o, $amp, $speed) {
    $o.X = $o.Base + [math]::Sin($o.Ck * $speed) * $amp
    $o.Face = if ([math]::Cos($o.Ck * $speed) -ge 0) { 1 } else { -1 }
}
function Get-SquatCount {                      # intrus installés au banc
    $n = 0
    foreach ($i in $ST.Intr) { if ($i.State -eq 'Squat') { $n++ } }
    return $n
}
# part du trajet (0 à 1) déjà parcourue par un intrus vers sa place ; 1 s'il est déjà installé
function Get-WalkProgress($i) {
    if ($i.State -ne 'Walk') { return 1.0 }
    $tot = [math]::Abs($i.TargetX - $i.StartX)
    if ($tot -lt 1) { return 1.0 }
    return [math]::Min(1.0, [math]::Abs($i.X - $i.StartX) / $tot)
}
function Get-ActiveIntruderCount {             # intrus présents qui ne sont ni en fuite ni en vol
    $n = 0
    foreach ($i in $ST.Intr) { if ($i.State -ne 'Flee' -and $i.State -ne 'Fly') { $n++ } }
    return $n
}
function Pick-Say($typeIdx) { $l = $INTRUDER_TYPES[$typeIdx].Say; return $l[$Rnd.Next(0, $l.Count)] }

function Spawn-Intruder {
    $t    = $Rnd.Next(0, $INTRUDER_TYPES.Count)
    $type = $INTRUDER_TYPES[$t]
    $act  = $type.Act
    $side = Get-SpawnSide
    # distance d'arrêt : ceux qui s'assoient ou se perchent viennent sur le banc, les autres restent debout plus ou moins loin
    if ($act -in 'sit', 'sitback', 'perch', 'boules', 'sniff') { $stop = $INTR_SIT_OFFSET }
    elseif ($act -in 'deliver', 'stretch', 'rap') { $stop = $Rnd.Next($INTR_DELIVER_STOP_MIN, $INTR_DELIVER_STOP_MAX) }
    else { $stop = $Rnd.Next($INTR_STOP_MIN, $INTR_STOP_MAX) }
    $speed = $Rnd.Next($INTR_SPEED_MIN, $INTR_SPEED_MAX)
    if ($type.Acc -eq 'pigeon') { $speed = $INTR_PIGEON_SPEED }
    elseif ($type.Acc -eq 'dog') { $speed = $INTR_DOG_SPEED }
    elseif ($act -eq 'stretch') { $speed = $INTR_JOG_SPEED }
    $targetX = [double]($BENCHX - $side.Dir * $stop)
    $i = @{
        T = $t; Act = $act; State = 'Walk'
        X = $side.X; Dir = $side.Dir; Speed = $speed
        TargetX = $targetX; Base = $targetX; StartX = [double]$side.X
        Ph = $Rnd.NextDouble() * 6; Ck = 0.0; Face = 1
        Bub = (Pick-Say $t); BubT = $INTR_SAY_TIME; BubCd = $INTR_SAY_FIRST_DELAY
        WantsDuel = (($act -eq 'rap') -or (-not $type.NoDuel -and ($Rnd.NextDouble() -lt $INTR_DUEL_CHANCE)))
        Dueled = $false; BeatN = 0; Started = $false
        FleeDir = 1; ActT = 2.0 + $Rnd.NextDouble() * 2; Flash = 0.0
        Alt = 0.0; Phase = ''; AimT = 0.0; UntouchT = 0.0
    }
    if ($type.Acc -eq 'pigeon' -and $Rnd.NextDouble() -lt $PIGEON_BOMB_CHANCE) {      # pigeon bombardier : il vole au lieu de marcher
        $i.Act = 'bomb'; $i.State = 'Fly'; $i.Phase = 'In'; $i.Alt = [double]$PIGEON_ALT; $i.Speed = [double]$PIGEON_FLY_SPEED
        $i.Bub = $PIGEON_SAY[$Rnd.Next(0, $PIGEON_SAY.Count)]
    }
    [void]$ST.Intr.Add($i)
    Play-Sfx 'IntruderComes'
}
# le chien lève la patte (immédiatement à son arrivée au banc, puis périodiquement) ; il est intouchable tant que dure son pipi
function Get-DogPeeTime {                                                 # durée du pipi = durée du son (pour que le chien soit intouchable aussi longtemps qu'on l'entend)
    $s = $Sfx['DogPee']
    if ($null -ne $s) {
        try { $n = $s.Pool[0].NaturalDuration; if ($n.HasTimeSpan -and $n.TimeSpan.TotalSeconds -gt 0.2) { return [math]::Min([double]$ACT_DOG_PEE_MAX, $n.TimeSpan.TotalSeconds) } } catch { }
    }
    return [double]$ACT_DOG_PEE_TIME
}
function Start-DogPee($i) {
    $i.Flash = Get-DogPeeTime
    $i.ActT  = $ACT_DOG_EVERY + $Rnd.NextDouble() * $ACT_DOG_JITTER      # délai avant le prochain pipi
    Add-Fx 'PSSSS' $i.X ($GND - 70) 1.0 '#ffe066'
    Play-Sfx 'DogPee'; $script:DogPeeSfxOn = $true
}
function Test-DogPeeing($i) { return ($i.Act -eq 'sniff' -and $i.State -eq 'Squat' -and $i.Flash -gt 0) }
# intouchable : le chien qui pisse, ou l'intrus qui vient de gagner un défi contre le joueur
function Test-Untouchable($i) { return ((Test-DogPeeing $i) -or ($i.UntouchT -gt 0)) }
function Set-Untouchable($i) {
    if ($INTR_UNTOUCHABLE_TIME -le 0) { return }
    $i.UntouchT = [double]$INTR_UNTOUCHABLE_TIME
    Add-Fx 'IMMUNITÉ !' $i.X ($GND - 150) 1.4 '#ffe066'
}
# coupe le son du pipi dès qu'aucun chien ne pisse plus (pipi fini, chien parti en fuite ou retiré)
function Update-DogPeeSound {
    if (-not $script:DogPeeSfxOn) { return }
    foreach ($i in $ST.Intr) { if (Test-DogPeeing $i) { return } }
    Stop-Sfx 'DogPee'; $script:DogPeeSfxOn = $false
}
# un intrus qui gagne un défi (ou dont le défi est refusé) court jusqu'à sa place au banc, puis la squatte
function Send-ToBench($i) {
    $i.Speed = [double]$INTR_RUN_SPEED
    if ([math]::Abs($i.X - $i.TargetX) -lt 1) {
        $i.State = 'Squat'; $i.X = $i.TargetX; $i.Base = $i.TargetX; Play-Sfx 'Squat'
        Check-BenchKnock $i
    } else {
        $i.State = 'Walk'; $i.Dir = if ($i.X -lt $i.TargetX) { 1 } else { -1 }
    }
}
# le joueur est projeté du côté $dir : à terre pendant $PL_FALL_TIME (aucune action possible), puis debout ; perd $repLoss de réputation
function Start-Fall([int]$dir, [double]$repLoss) {
    $ST.FallX0 = [double]$ST.PX
    $ST.FallX1 = Clamp ($ST.PX + $dir * $PL_FALL_DIST) $PL_EDGE_MARGIN ($SCW - $PL_EDGE_MARGIN)
    $ST.PState = 'Fallen'; $ST.FallT = [double]$PL_FALL_TIME; $ST.Face = -$dir
    $ST.MoveLock = $false; $ST.PunchT = 0.0
    $ST.Rep -= $repLoss
    $ST.Shake = $SHAKE_KNOCK
}
# un intrus qui prend sa place pendant que le joueur est allongé (assez près) le frappe : le joueur tombe du banc
function Knock-Player($i) {
    $dir = Dir-To $i.X $ST.PX                                   # le joueur est projeté à l'opposé de l'intrus
    Start-Fall $dir $REP_BENCH_KNOCK
    $i.PunchT = 0.3; $i.PunchDir = $dir
    Set-Bubble $i 'Dégage de mon banc !' $INTR_SAY_TIME
    Add-Fx 'BAM !' $i.X ($GND - 90) 0.8 '#ffd23f'
    Add-Fx ('ÉJECTÉ ! -{0:0.#}' -f $REP_BENCH_KNOCK) $ST.FallX1 ($GND - 110) 1.4 '#ff5252'
    Play-Sfx 'KnockDown'
}
function Check-BenchKnock($i) {
    if ($ST.PState -ne 'Bench') { return }
    if ([math]::Abs($i.X - $ST.PX) -gt $INTR_KNOCK_REACH) { return }
    Knock-Player $i
}

# ----------------------------------------------------------------------- Défis
function Pick-Opp($kind) {
    $c = if ($kind -eq 'puits') { $DUEL_CHOICES_PUITS } else { $DUEL_CHOICES_CLASSIC }
    return $c[$Rnd.Next(0, $c.Count)]
}
function Start-Duel($intr) {
    $kind = if ($INTRUDER_TYPES[$intr.T].Act -eq 'rap') { 'rap' } else { $DUEL_KINDS[$Rnd.Next(0, $DUEL_KINDS.Count)] }      # le rappeur impose sa battle de rap
    $max = if ($kind -eq 'rap') { [double]($DUEL_RAP_FIRST + ($DUEL_RAP_NOTES - 1) * $DUEL_RAP_GAP + $DUEL_RAP_WINDOW + 0.5) } else { [double]$DUEL_TIME[$kind] }
    $d = @{ Kind = $kind; Intr = $intr; Max = $max; T = $max; Result = $null; ResT = 0.0; Msg = ''; Count = 0; Need = $DUEL_SPAM_PRESSES; Opp = $null; Key = ''; MomWoke = $false; Notes = $null; Hits = 0 }
    if ($kind -in 'pfc', 'puits') { $d.Opp = Pick-Opp $kind }
    elseif ($kind -eq 'reflex') { $d.Key = $DUEL_REFLEX_KEYS[$Rnd.Next(0, $DUEL_REFLEX_KEYS.Count)] }
    elseif ($kind -eq 'rap') {
        $d.Notes = @(for ($n = 0; $n -lt $DUEL_RAP_NOTES; $n++) { @{ Key = $DUEL_RAP_KEYS[$Rnd.Next(0, $DUEL_RAP_KEYS.Count)]; At = [double]($DUEL_RAP_FIRST + $n * $DUEL_RAP_GAP); State = 'Wait' } })
    }
    $intr.State = 'Duel'; $intr.Dueled = $true
    Set-Bubble $intr 'DÉFI ÉCLAIR !' 1.5
    $ST.Duel = $d
    Play-Sfx 'DefiStart'
}
function Duel-Key($k) {
    $d = $ST.Duel
    if ($null -eq $d -or $null -ne $d.Result) { return }
    if ($k -in $KEY.DuelRefuse) {                       # refus : demi-défaite
        $d.Result = 'refuse'; $d.Msg = 'Dégonflé...'; $d.ResT = $DUEL_RESULT_TIME
        Play-Sfx 'DefiRefuse'
        return
    }
    switch ($d.Kind) {
        { $_ -in 'pfc', 'puits' } {
            $choice = $null
            if ($k -in 'D1', 'NumPad1') { $choice = 'Pierre' }
            elseif ($k -in 'D2', 'NumPad2') { $choice = 'Feuille' }
            elseif ($k -in 'D3', 'NumPad3') { $choice = 'Ciseaux' }
            elseif ($d.Kind -eq 'puits' -and $k -in 'D4', 'NumPad4') { $choice = 'Puits' }
            if ($null -eq $choice) { return }
            if ($choice -eq $d.Opp) {                     # égalité : on rejoue
                $d.Msg = "Égalité ! Lui aussi : $choice. Rejoue !"
                $d.Opp = Pick-Opp $d.Kind
                $d.T = $d.Max
                Play-Sfx 'DefiDraw'
                return
            }
            $iWin = ($DUEL_BEATS[$choice] -contains $d.Opp)
            $d.Result = if ($iWin) { 'win' } else { 'lose' }
            $d.Msg = "Toi : $choice   |   Lui : $($d.Opp)"
            $d.ResT = $DUEL_RESULT_TIME
            Duel-Sound $d.Result
        }
        'reflex' {
            if ($k -eq $d.Key) { $d.Result = 'win'; $d.Msg = 'Réflexes de malade !'; $d.ResT = $DUEL_RESULT_TIME; Duel-Sound 'win' }
            elseif ($k.Length -eq 1) { $d.Result = 'lose'; $d.Msg = "Raté : c'était $($d.Key)."; $d.ResT = $DUEL_RESULT_TIME; Duel-Sound 'lose' }
        }
        'rap' {
            if ($k -notin $DUEL_RAP_KEYS) { return }
            $el = $d.Max - $d.T
            $best = $null; $bd = 1000.0
            foreach ($nt in $d.Notes) {
                if ($nt.State -eq 'Wait') {
                    $dd = [math]::Abs($nt.At - $el)
                    if ($dd -lt $bd) { $bd = $dd; $best = $nt }
                }
            }
            if ($null -eq $best -or $bd -gt $DUEL_RAP_WINDOW) { return }          # aucune note à portée : la touche est ignorée
            if ($k -eq $best.Key) { $best.State = 'Hit'; $d.Hits++; Play-Sfx 'RapHit' }
            else { $best.State = 'Miss'; Play-Sfx 'RapMiss' }
        }
        'spam' {
            if ($k -in $KEY.Punch) {
                $d.Count++
                Mom-Noise $d
                if ($d.Count -ge $d.Need) { $d.Result = 'win'; $d.Msg = 'Il a lâché !'; $d.ResT = $DUEL_RESULT_TIME; Duel-Sound 'win' }
            }
        }
    }
}
function Finish-Duel {
    $d = $ST.Duel; $i = $d.Intr
    if ($d.Result -eq 'win') {
        $ST.Rep += $REP_DUEL_WIN; $ST.Score += $SCORE_DUEL_WIN
        Make-Flee $i 'OK OK, je me casse...' (Dir-To $ST.PX $i.X)
        Add-Fx ('RESPECT +' + $REP_DUEL_WIN) $i.X ($GND - 100) 1.2 '#7CFC00'
        Start-RepBoost
    } elseif ($d.Result -eq 'refuse') {
        $loss = $REP_DUEL_LOSE * $DUEL_REFUSE_FACTOR
        $ST.Rep -= $loss
        Send-ToBench $i; Set-Bubble $i 'Poule mouillée !' $INTR_SAY_TIME
        if ($INTR_UNTOUCHABLE_ON_REFUSE) { Set-Untouchable $i }
        Add-Fx ('DÉGONFLÉ -{0:0.#}' -f $loss) $ST.PX ($GND - 100) 1.2 '#ff9f1c'
        $ST.Shake = $SHAKE_DUEL_LOSS * $DUEL_REFUSE_FACTOR
    } else {
        $ST.Rep -= $REP_DUEL_LOSE
        Send-ToBench $i; Set-Bubble $i 'Haha, nul !' $INTR_SAY_TIME
        Set-Untouchable $i
        Add-Fx ('HONTE -' + $REP_DUEL_LOSE) $ST.PX ($GND - 100) 1.2 '#ff5252'
        $ST.Shake = $SHAKE_DUEL_LOSS
    }
    $ST.Duel = $null; $ST.DuelCd = $DUEL_COOLDOWN
    Wake-Baby                                    # quelle que soit l'issue, un défi près de la poussette réveille le bébé
}

# ----------------------------------------------------------- Actions du joueur
function Interact {
    if (($ST.PState -in 'Bench', 'Stand') -and (Gerard-Ready)) { Receive-Parcel; return }      # le colis de Gérard passe avant le banc
    switch ($ST.PState) {
        'Bench'  { $ST.PState = 'Stand'; Play-Sfx 'InteractOutBench' }
        'Hidden' { $ST.PState = 'Stand'; Play-Sfx 'InteractBush' }      # sortir est possible même pendant le passage (mais fatal si les keufs sont déjà là)
        'Stand'  {
            if ([math]::Abs($ST.PX - $BENCHX) -lt $PL_BENCH_REACH) { $ST.PState = 'Bench'; $ST.PX = [double]$BENCHX; $ST.MoveLock = $true; Play-Sfx 'InteractInBench' }
            elseif ([math]::Abs($ST.PX - $BUSHX) -lt $PL_BUSH_REACH) { $ST.PState = 'Hidden'; $ST.PX = [double]$BUSHX; $ST.MoveLock = $true; Play-Sfx 'InteractBush' }
        }
    }
}
# $true si l'acteur $o (peut être $null) est à portée de poing du joueur
function Test-PunchRange($o) { return ($null -ne $o -and [math]::Abs($o.X - $ST.PX) -lt $PL_PUNCH_RANGE) }
# la première cible touchée décide du sens dans lequel le joueur se tourne ; renvoie le sens de fuite de la cible
function Register-PunchHit($o) {
    $away = Dir-To $ST.PX $o.X
    if (-not $ST.PunchHit) { $ST.Face = $away; $ST.PunchHit = $true }
    return $away
}
function Punch {
    if ($ST.PState -in 'Hidden', 'Fallen' -or $ST.PunchCd -gt 0) { return }
    $ST.PunchCd = $PL_PUNCH_COOLDOWN; $ST.PunchT = $PL_PUNCH_TIME
    $ST.PunchHit = $false
    # intrus : ils s'enfuient (+ réputation et respect)
    foreach ($i in @($ST.Intr)) {
        if ($i.State -notin 'Flee', 'Fly' -and (Test-PunchRange $i)) {
            if (Test-Untouchable $i) { Add-Fx 'INTOUCHABLE !' $i.X ($GND - 100) 0.7 '#ffe066'; continue }      # le chien finit son pipi / le gagnant du défi savoure
            $away = Register-PunchHit $i
            $hs = $INTRUDER_TYPES[$i.T].Hit; if (-not $hs) { $hs = $INTR_HIT_SAY }
            Make-Flee $i $hs[$Rnd.Next(0, $hs.Count)] $away
            $ST.Rep += $REP_PUNCH; $ST.Score += $SCORE_PUNCH
            Add-Fx 'PAF !' $i.X ($GND - 90) 0.8 '#ffd23f'
            $ST.Shake = $SHAKE_PUNCH
        }
    }
    # dealer louche : il file ses pétards (gros respect + un peu de réputation)
    $dl = $ST.Dealer
    if ((Test-PunchRange $dl) -and -not $dl.Dealt -and $dl.State -in 'Walk', 'Wait') {
        $away = Register-PunchHit $dl
        $dl.Dealt = $true
        Send-Away $dl 'Tiens ! Prends tout !' $away
        $ST.Rep += $DEALER_REP; $ST.Score += $DEALER_SCORE
        Start-RepBoost
        Add-Fx ('RESPECT +{0:N0}' -f $DEALER_SCORE) $dl.X ($GND - 120) 1.8 '#ffd23f'
        Add-Fx ('PÉTARDS RÉCUPÉRÉS ! +' + $DEALER_REP) $dl.X ($GND - 95) 1.6 '#7CFC00'
        $ST.Shake = $SHAKE_PUNCH
        Play-Sfx 'DealerDeal'
    }
    # maman à poussette : HONTE
    $mom = $ST.Mom
    if ((Test-PunchRange $mom) -and $mom.State -eq 'Walk') {
        $away = Register-PunchHit $mom
        Send-Away $mom 'Non mais ça va pas la tête ?!' $away
        $mom.Hit = $true
        $ST.Rep -= $MOM_REP_PUNCH
        Add-Fx ('LA HONTE ! -{0:0.#}' -f $MOM_REP_PUNCH) $mom.X ($GND - 110) 1.6 '#ff5252'
        $ST.Shake = $SHAKE_DUEL_LOSS
        Play-Sfx 'MomHit'
    }
    # papa à poussette (AK-47 dans la poussette) : BONUS
    $dad = $ST.Dad
    if ((Test-PunchRange $dad) -and $dad.State -eq 'Walk') {
        $away = Register-PunchHit $dad
        Send-Away $dad 'AÏE ! Tiens, prends ça et casse-toi !' $away
        $dad.Hit = $true
        $ST.Rep += $DAD_REP; $ST.Score += $DAD_SCORE
        Start-RepBoost
        Add-Fx ('RESPECT +{0:N0}' -f $DAD_SCORE) $dad.X ($GND - 120) 1.8 '#ffd23f'
        Add-Fx ('BONUS PAPA ! +' + $DAD_REP) $dad.X ($GND - 95) 1.6 '#7CFC00'
        $ST.Shake = $SHAKE_PUNCH
        Play-Sfx 'DadHit'
    }
    if ($ST.PunchHit) { Play-Sfx 'Coup' }
    else { Add-Fx 'fffuq' ($ST.PX + $ST.Face * 50) ($GND - 60) 0.5 '#cccccc'; Play-Sfx 'CoupVide' }
}

# --------------------------------------------------------------------- Défaite
function Set-AttackerRows($list) {
    foreach ($side in -1, 1) {
        $row = 0
        foreach ($a in @($list | Where-Object { $_.Side -eq $side } | Sort-Object { [math]::Abs($_.X - $ST.PX) })) { $a.Row = $row; $row++ }
    }
}
function Get-AttackerTarget($a) { return [double]($ST.PX + $a.Side * ($DEAD_COP_SIDE + $a.Row * $DEAD_ATK_SPACING)) }

# $cause : 'spotted' (repéré par la patrouille : keufs ou dealers armés) | 'rep' (réputation à zéro : les dealers) | 'squat' (trop d'intrus au banc : eux-mêmes)
function Lose($cause) {
    $p = $ST.Patrol
    $atk = New-Object System.Collections.ArrayList
    if ($cause -eq 'squat') {
        $who = 'Intr'
        foreach ($i in @($ST.Intr | Where-Object { $_.State -eq 'Squat' })) {      # les squatteurs se jettent sur le joueur
            $side = if ($i.X -lt $ST.PX) { -1 } else { 1 }
            [void]$atk.Add(@{ X = [double]$i.X; Kind = 'Intr'; T = $i.T; Side = $side; Row = 0 })
            $ST.Intr.Remove($i)
        }
    }
    elseif ($cause -eq 'spotted') {
        $who = if ($p.Kind -eq 'Dealer') { 'Dealer' } else { 'Cop' }
        [void]$atk.Add(@{ X = [double]$p.X; Kind = $who; T = 0; Side = -1; Row = 0 })
        [void]$atk.Add(@{ X = [double]($p.X - $COP_GAP); Kind = $who; T = 0; Side = 1; Row = 0 })
    }
    else {                                                                          # réputation à zéro : un dealer par côté
        $who = 'Dealer'
        [void]$atk.Add(@{ X = [double]$COP_START_X; Kind = 'Dealer'; T = 0; Side = -1; Row = 0 })
        [void]$atk.Add(@{ X = [double]($SCW - $COP_START_X); Kind = 'Dealer'; T = 0; Side = 1; Row = 0 })
    }
    Set-AttackerRows $atk
    $ST.Duel = $null; $ST.WinOn = $false; $ST.ReliefOn = $false
    if ($ST.PState -eq 'Fallen') { $ST.FallT = 0.0; $ST.PX = $ST.FallX1 }     # défaite en pleine chute : le joueur atterrit
    $ST.Dead = @{ Phase = 0; T = 0.0; Cause = $cause; Who = $who; A = $atk; DragDir = 1; OffT = 0.0; FxT = 0.0; Sat = $false }
    $ST.Mode = 'Dead'; $ST.Shake = $SHAKE_DEFEAT
    Stop-Sfx 'Sirene'; Stop-Sfx 'GangApproach'; Stop-Sfx 'Search'; Play-Sfx 'Arrestation'
}
function Test-Defeat {
    if ($ST.Rep -le 0) { $ST.Rep = 0; Lose 'rep'; return $true }
    if ((Get-SquatCount) -ge $SQUAT_LOSE_COUNT) { Lose 'squat'; return $true }
    return $false
}
function Update-Dead($dt) {
    $D = $ST.Dead
    $D.T += $dt
    switch ($D.Phase) {
        0 {     # les assaillants foncent sur le joueur
            $near = $true
            foreach ($a in $D.A) {
                $dx = (Get-AttackerTarget $a) - $a.X
                $a.X += [math]::Sign($dx) * [math]::Min($DEAD_COP_SPEED * $dt, [math]::Abs($dx))
                if ([math]::Abs($dx) -ge 2) { $near = $false }
            }
            if ($near -or $D.T -gt $DEAD_GRAB_TIMEOUT) {
                $D.Phase = 1; $ST.PState = 'Stand'
                $D.DragDir = if ($ST.PX -gt $SCW / 2) { 1 } else { -1 }
            }
        }
        1 {     # ils l'emmènent hors de l'écran
            $ST.PX += $D.DragDir * $DEAD_DRAG_SPEED * $dt
            foreach ($a in $D.A) { $a.X = Get-AttackerTarget $a }
            $ST.Ph += $dt * 10
            if (Test-OffScreen $ST.PX $DEAD_OFFSCREEN_MARGIN) { $D.Phase = 2; $D.OffT = 0.0 }
        }
        2 {     # la marave, hors-champ
            $D.OffT += $dt; $D.FxT -= $dt
            if ($D.FxT -le 0) {
                $D.FxT = $DEAD_FX_EVERY
                Play-Sfx 'Coup'
                $fx = if ($D.DragDir -gt 0) { $SCW - 150 + $Rnd.Next(0, 110) } else { 40 + $Rnd.Next(0, 110) }
                Add-Fx $DEAD_FX_WORDS[$Rnd.Next(0, $DEAD_FX_WORDS.Count)] $fx (150 + $Rnd.Next(0, 270)) 0.9 $DEAD_FX_COLORS[$Rnd.Next(0, $DEAD_FX_COLORS.Count)]
                $ST.Shake = $SHAKE_OFFSCREEN
            }
            # à la toute fin de l'animation, un dealer s'installe sur le banc à la place du joueur
            if (-not $D.Sat -and $D.OffT -gt ($DEAD_OFFSCREEN_TIME - $DEAD_SIT_LEAD)) { $D.Sat = $true; $ST.BenchDealer = $true; Play-Sfx 'Squat' }
            if ($D.OffT -gt $DEAD_OFFSCREEN_TIME) {
                $ST.Mode = 'Over'; $ST.BenchDealer = $true
                if ([int]$ST.Score -gt $ST.Best) { $ST.Best = [int]$ST.Score }
            }
        }
    }
}

# ------------------ Mise à jour (joueur, réputation, patrouilles, apparitions)
# une bouffée de fumée à $x, $y (plafonnée à $SMOKE_MAX)
function Add-SmokePuff($x, $y) {
    if ($ST.Smoke.Count -ge $SMOKE_MAX) { return }
    [void]$ST.Smoke.Add(@{ x = $x; y = $y; vx = ($Rnd.NextDouble() - 0.3) * 16; vy = -(18 + $Rnd.NextDouble() * 14); r = 3.0; life = [double]$SMOKE_LIFE })
}
# la bouffée du pét' du joueur (selon sa posture)
function Emit-Smoke {
    switch ($ST.PState) {
        'Bench'  { Add-SmokePuff ($ST.PX - 38) ($GND - 56) }
        'Stand'  { Add-SmokePuff ($ST.PX + $ST.Face * 17) ($GND - 70) }
        'Hidden' { Add-SmokePuff ($BUSHX + 14) ($GND - 32) }
    }
}
function Update-Smoke($dt, $emit) {
    if ($emit) {
        $ST.SmokeT -= $dt
        if ($ST.SmokeT -le 0) { $ST.SmokeT = $SMOKE_EVERY; Emit-Smoke }
    }
    for ($k = $ST.Smoke.Count - 1; $k -ge 0; $k--) {
        $p = $ST.Smoke[$k]
        $p.life -= $dt; $p.x += $p.vx * $dt; $p.y += $p.vy * $dt; $p.r += $SMOKE_GROWTH * $dt
        if ($p.life -le 0) { $ST.Smoke.RemoveAt($k) }
    }
}
function Update-Fx($dt) {
    for ($k = $ST.Fx.Count - 1; $k -ge 0; $k--) {
        $f = $ST.Fx[$k]
        $f.Life -= $dt; $f.Y -= $FX_RISE_SPEED * $dt
        if ($f.Life -le 0) { $ST.Fx.RemoveAt($k) }
    }
}

function Update-Player($dt) {
    $ST.Moving = $false
    if ($ST.PState -eq 'Fallen') {                       # à terre : la chute se déroule, aucune action possible
        $ST.FallT -= $dt
        $p = Clamp (1.0 - $ST.FallT / $PL_FALL_TIME) 0 1
        $ST.PX = $ST.FallX0 + ($ST.FallX1 - $ST.FallX0) * [math]::Min(1.0, $p * 4.0)
        if ($ST.FallT -le 0) { $ST.PState = 'Stand' }
        return
    }
    if ($null -ne $ST.Duel) { return }
    $goL = Held-Any $KEY.Left
    $goR = Held-Any $KEY.Right
    # verrou : si on est entré au banc/buisson en maintenant une flèche, on attend qu'elle soit relâchée
    if (-not $goL -and -not $goR) { $ST.MoveLock = $false; return }
    if ($goL -eq $goR -or $ST.MoveLock) { return }
    if ($ST.PState -eq 'Hidden') { $ST.PState = 'Stand'; Play-Sfx 'InteractBush' }      # sortir est possible même pendant le passage des keufs
    elseif ($ST.PState -eq 'Bench') { $ST.PState = 'Stand'; Play-Sfx 'InteractOutBench' }
    $dm = if ($goR) { 1 } else { -1 }
    $ST.Face = $dm
    $ST.PX = Clamp ($ST.PX + $dm * $PL_SPEED * $dt) $PL_EDGE_MARGIN ($SCW - $PL_EDGE_MARGIN)
    $ST.Moving = $true; $ST.Ph += $dt * 9
}
function Update-Reputation($dt) {
    if ($null -ne $ST.Duel) { return }          # réputation figée pendant un défi (le boost aussi)
    $boost = 1.0
    if ($ST.RepBoostT -gt 0) { $boost = [double]$REP_BOOST_MULT; $ST.RepBoostT = [math]::Max(0.0, $ST.RepBoostT - $dt) }
    # Momo assis sur le banc compte comme si le joueur y était allongé : gain à la place de la perte (quel que soit l'état du joueur)
    $momoSeat = ($MOMO_COUNTS_AS_SEATED -and $null -ne $ST.Momo -and $ST.Momo.State -eq 'Sit')
    if ($ST.PState -eq 'Bench' -or $momoSeat) {
        $ST.Rep += $REP_GAIN_BENCH * $boost * $dt; $ST.Score += $SCORE_BENCH_PER_SEC * $dt
    } else {
        switch ($ST.PState) {
            { $_ -in 'Stand', 'Fallen' } { $ST.Rep -= $REP_DRAIN_STAND * $dt }
            'Hidden' { $ST.Rep -= $REP_DRAIN_HIDDEN * $dt }
        }
    }
    # plafond appliqué AVANT l'usure des squatteurs : sinon, à $REP_MAX, le gain du banc (perdu au plafond) compense la perte et la réputation ne baisse jamais
    $ST.Rep = [math]::Min([double]$REP_MAX, $ST.Rep)
    foreach ($i in $ST.Intr) { if ($i.State -eq 'Squat') { $ST.Rep -= $REP_DRAIN_SQUAT * $dt } }      # chaque squatteur use la réputation (annule donc le décompte de victoire)
}
# début de l'alerte : keufs OU dealers armés (AK-47) arrivent ; les intrus fuient, le joueur doit se planquer
function Start-PatrolAlert {
    $P = $ST.Patrol
    # une patrouille sur quelques-unes est celle des dealers armés, une fois le temps de jeu écoulé
    $gang = ($ST.Elapsed -ge $GANG_FIRST_AFTER -and $Rnd.NextDouble() -lt $GANG_CHANCE)
    $P.Kind  = if ($gang) { 'Dealer' } else { 'Cop' }
    $P.State = 'Warn'
    $P.T     = if ($gang) { $GANG_WARN_TIME } else { $COP_WARN_TIME }
    Play-Sfx $(if ($gang) { 'GangApproach' } else { 'Sirene' })
    $say = if ($gang) { 'DES AK ! PTAIN !' } else { 'LES KEUFS ! BOLOSS !' }
    $fled = 0
    foreach ($i in @($ST.Intr)) {
        if ($i.State -ne 'Flee') { Make-Flee $i $say (Get-PanicDir $i.X); $fled++ }
    }
    if ($fled -gt 0) { Play-Sfx 'IntruderFlees' }
    $ST.Duel = $null
    Set-Banner $(if ($gang) { 'UN GANG SE POINTE ! Planque-toi dans l''buisson !' } else { 'LES KEUFS ! Planque-toi dans l''buisson !' })
}
# Idle (attente) -> Warn (alerte) -> Pass (la patrouille traverse l'écran) -> Idle ; retourne $true si le joueur est repéré (défaite déclenchée)
function Update-Patrol($dt) {
    $P = $ST.Patrol
    switch ($P.State) {
        'Idle' {
            $P.T -= $dt
            if ($P.T -le 0) { Start-PatrolAlert }
        }
        'Warn' {
            $P.T -= $dt
            if ($P.T -le 0) {
                $P.State = 'Pass'; $P.X = [double]$COP_START_X
                $P.Bub = if ($P.Kind -eq 'Dealer') { $GANG_SAY[$Rnd.Next(0, $GANG_SAY.Count)] } else { $COP_SAY[$Rnd.Next(0, $COP_SAY.Count)] }
                Stop-Sfx 'Sirene'; Stop-Sfx 'GangApproach'
                Play-Sfx 'Search'                                         # même son de recherche pour les deux
            }
        }
        'Pass' {
            $gang = ($P.Kind -eq 'Dealer')
            $P.X += $(if ($gang) { $GANG_SPEED } else { $COP_SPEED }) * $dt
            if ($ST.PState -ne 'Hidden' -and $P.X -gt $COP_SPOT_X) { Lose 'spotted'; return $true }
            if ($P.X -gt $SCW + $COP_EXIT_MARGIN) {
                $P.State = 'Idle'
                Stop-Sfx 'Search'
                $P.T = [math]::Max($COP_EVERY_MIN, $COP_EVERY_START - $ST.Elapsed / $COP_EVERY_RAMP_SEC) + $Rnd.NextDouble() * $COP_EVERY_JITTER
                $ST.Score += $SCORE_PATROL
                $who = if ($gang) { 'Ils se sont barrés' } else { 'Ces boloss t''ont raté' }
                Set-Banner "$who. Tranquille, man.  (+$SCORE_PATROL)"
                $ST.SpawnT = $SPAWN_AFTER_PATROL
            }
        }
    }
    return $false
}
# arrivée des intrus : plus nombreux et plus fréquents quand la difficulté monte
function Update-Spawns($dt) {
    if ($ST.Patrol.State -ne 'Idle') { return }
    $ST.SpawnT -= $dt
    if ($ST.SpawnT -gt 0) { return }
    $k = (Get-Difficulty) / 100.0
    $maxIntruders = [math]::Min([int]$INTR_MAX_HARD_CAP, [math]::Max(1, [int][math]::Round($INTR_MAX_AT_100 * $k)))
    if ((Get-ActiveIntruderCount) -lt $maxIntruders) { Spawn-Intruder }
    $ST.SpawnT = ($SPAWN_EVERY_AT_100 + $Rnd.NextDouble() * $SPAWN_JITTER) / [math]::Max(0.1, $k)
}
# ce que fait un intrus une fois installé au banc (selon son activité)
function Update-Squatter($i, $dt) {
    $i.BubCd -= $dt
    if ($i.BubCd -le 0) {
        $i.BubCd = $INTR_SAY_EVERY_MIN + $Rnd.NextDouble() * $INTR_SAY_EVERY_JITTER
        Set-Bubble $i (Pick-Say $i.T) $INTR_SAY_TIME
    }
    if ($i.Flash -gt 0) { $i.Flash -= $dt }                         # durée du flash (appareil photo, selfie) ou de la pose du chien
    switch ($i.Act) {
        'ride'   { Move-Pacing $i $ACT_RIDE_AMP $ACT_RIDE_SPEED }   # Kevin fait des allers-retours en trottinette autour du banc
        'pace'   { Move-Pacing $i $ACT_PACE_AMP $ACT_PACE_SPEED }   # le voisin fait les cent pas, pétition en main
        'photo'  {                                                  # le touriste mitraille le banc
            if (Test-ActionDue $i $dt $ACT_PHOTO_EVERY $ACT_PHOTO_JITTER) {
                $i.Flash = $ACT_PHOTO_FLASH
                Add-Fx 'CLIC !' $i.X ($GND - 110) 0.6 '#ffffff'
            }
        }
        'perch'  {                                                  # le pigeon perché sur le dossier... fait ses besoins
            if (Test-ActionDue $i $dt $ACT_PERCH_EVERY $ACT_PERCH_JITTER) { Add-Fx 'PLOP' $i.X ($GND - 90) 0.9 '#f5f5f5' }
        }
        'selfie' {                                                  # l'influenceuse mitraille ses selfies
            if (Test-ActionDue $i $dt $ACT_SELFIE_EVERY $ACT_SELFIE_JITTER) {
                $i.Flash = $ACT_PHOTO_FLASH
                Add-Fx 'CLIC !' $i.X ($GND - 125) 0.5 '#ff9de2'
            }
        }
        'boules' {                                                  # papi Marcel astique ses boules
            if (Test-ActionDue $i $dt $ACT_BOULES_EVERY $ACT_BOULES_JITTER) { Add-Fx 'TING !' $i.X ($GND - 90) 0.7 '#e0e0e0' }
        }
        'sniff'  {                                                  # le chien renifle le banc, puis lève la patte
            if ($i.Flash -le 0 -and (Test-ActionDue $i $dt $ACT_DOG_EVERY $ACT_DOG_JITTER)) { Start-DogPee $i }
        }
        'rap'    {                                                  # le rappeur tape du pied en rythme : l'écran vibre à chaque temps
            if (-not $i.Started) { $i.Started = $true; Play-Sfx 'RapBeat' }
            $beat = [math]::Floor($i.Ck / $ACT_RAP_BEAT)
            if ($beat -ne $i.BeatN) {
                $i.BeatN = $beat
                $ST.Shake = [math]::Max([double]$ST.Shake, [double]$SHAKE_RAP)
                if (([int]$beat % 4) -eq 0) { Add-Fx 'BOUM !' $i.X ($GND - 100) 0.6 '#ff4fd8' }
            }
        }
    }
}
# pigeon bombardier : In (vole jusqu'au-dessus du joueur) -> Aim (visée, marqueur au sol) -> fiente lâchée -> Out (repart)
function Bomber-Leave($i, $text) {
    $i.Phase = 'Out'; $i.Dir = if ($i.X -lt $SCW / 2) { -1 } else { 1 }
    Set-Bubble $i $text $INTR_FLEE_SAY_TIME
}
function Update-Bomber($i, $dt) {
    switch ($i.Phase) {
        'In' {
            $i.Dir = Dir-To $i.X $ST.PX
            $dx = [math]::Abs($ST.PX - $i.X)
            if ($ST.PState -eq 'Hidden') {                      # le buisson protège : il patiente au-dessus, puis abandonne
                $i.AimT += $dt
                if ($i.AimT -gt $PIGEON_HIDE_PATIENCE) { Bomber-Leave $i 'Rrrou... (il est où, l''autre ?)'; return }
            }
            if ($dx -gt 8) { $i.X += $i.Dir * [math]::Min($i.Speed * $dt, $dx) }
            elseif ($ST.PState -ne 'Hidden') {
                $i.Phase = 'Aim'; $i.AimT = [double]$PIGEON_AIM_TIME
                Set-Bubble $i 'ROU-ROU !' ($PIGEON_AIM_TIME + 0.4)
                Play-Sfx 'PigeonFly'
            }
        }
        'Aim' {
            $i.AimT -= $dt
            if ($i.AimT -le 0) {
                [void]$ST.Drops.Add(@{ X = [double]$i.X; Alt0 = [double]$i.Alt; T = 0.0; Dur = [double]$PIGEON_DROP_FALL })
                Bomber-Leave $i 'Rrrrou. (mission accomplie)'
            }
        }
        'Out' {
            $i.X += $i.Dir * $i.Speed * 1.4 * $dt
            if (Test-OffScreen $i.X) { Play-Sfx 'IntruderLeaves'; $ST.Intr.Remove($i) }
        }
    }
}
# fientes en chute : à l'impact, le joueur est touché s'il est assez près (sauf planqué dans le buisson)
function Update-Drops($dt) {
    if ($ST.PoopT -gt 0) { $ST.PoopT -= $dt }
    foreach ($d in @($ST.Drops)) {
        $d.T += $dt
        if ($d.T -lt $d.Dur) { continue }
        $ST.Drops.Remove($d)
        if ($ST.PState -ne 'Hidden' -and [math]::Abs($ST.PX - $d.X) -lt $PIGEON_HIT_DIST) {
            $ST.Rep -= $REP_PIGEON_POOP; $ST.PoopT = [double]$PIGEON_STAIN_TIME
            Add-Fx ('SPLATCH ! -{0:0.#}' -f $REP_PIGEON_POOP) $ST.PX ($GND - 120) 1.6 '#ff5252'
            $ST.Shake = $SHAKE_PUNCH
            Play-Sfx 'PigeonPoop'
        } else {
            Add-Fx 'splotch' $d.X ($GND - 30) 0.8 '#e0e0e0'
        }
    }
}
function Update-Intruders($dt) {
    foreach ($i in @($ST.Intr)) {
        $i.Ph += $dt * 8
        $i.Ck += $dt
        if ($i.BubT -gt 0) { $i.BubT -= $dt }
        if ($i.PunchT -gt 0) { $i.PunchT -= $dt }
        if ($i.UntouchT -gt 0) { $i.UntouchT -= $dt }
        switch ($i.State) {
            'Walk' {
                $i.X += $i.Dir * $i.Speed * $dt
                if (Test-Reached $i) {
                    $i.State = 'Squat'; $i.X = $i.TargetX; $i.Base = $i.TargetX
                    Play-Sfx 'Squat'
                    Check-BenchKnock $i
                    if ($i.Act -eq 'sniff') { Start-DogPee $i }          # le chien pisse sans délai sur le banc
                }
            }
            'Squat' { Update-Squatter $i $dt }
            'Fly'   { Update-Bomber $i $dt }
            'Flee' {
                $i.X += $i.FleeDir * $INTR_FLEE_SPEED * $dt
                if (Test-OffScreen $i.X) { Play-Sfx 'IntruderLeaves'; $ST.Intr.Remove($i) }
            }
        }
    }
    Update-DogPeeSound
}
# --------------------------------------------------------- Dealer (bonus rare)
function Spawn-Dealer {
    $side = Get-SpawnSide
    $stop = $Rnd.Next($DEALER_STOP_MIN, $DEALER_STOP_MAX)
    $ST.Dealer = @{
        X = $side.X; Dir = $side.Dir; TargetX = [double]($BENCHX - $side.Dir * $stop)
        State = 'Walk'; T = [double]$DEALER_STAY; Ph = 0.0; Dealt = $false
        Bub = 'Psst... t''veux des pétards ?'; BubT = $INTR_SAY_TIME; FleeDir = 1
    }
    Play-Sfx 'DealerComes'
}
# Walk (il arrive) -> Wait (il attend le joueur) -> Leave (il repart) ; il décampe dès qu'une patrouille arrive
function Update-Dealer($dt) {
    $d = $ST.Dealer
    if ($null -eq $d) {
        if (Test-SpawnDue 'DealerT' $dt) { Spawn-Dealer; $ST.DealerT = Rand-Range $DEALER_EVERY_MIN $DEALER_EVERY_MAX }
        return
    }
    Tick-Actor $d $dt 8
    if ($ST.Patrol.State -ne 'Idle' -and $d.State -in 'Walk', 'Wait') { Send-Away $d 'Ça sent le roussi ! Je disparais.' (Get-PanicDir $d.X) }
    switch ($d.State) {
        'Walk' {
            $d.X += $d.Dir * $DEALER_SPEED * $dt
            if (Test-Reached $d) { $d.State = 'Wait'; $d.X = $d.TargetX }
        }
        'Wait' {
            $d.T -= $dt
            if ($d.T -le 0) { Send-Away $d 'Bon... tant pis.' (Get-ExitDir $d.X) }
        }
        'Leave' {
            $speed = if ($d.Dealt) { $INTR_FLEE_SPEED } else { $DEALER_SPEED * 2 }
            $d.X += $d.FleeDir * $speed * $dt
            if (Test-OffScreen $d.X) { $ST.Dealer = $null }
        }
    }
}

# ----------------------------------------------- Maman à poussette (innocente)
function Spawn-Mom {
    $side = Get-SpawnSide
    $ST.Mom = @{ X = $side.X; Dir = $side.Dir; State = 'Walk'; Ph = 0.0; FleeDir = 1; Hit = $false; Bub = ''; BubT = 0.0; SayCd = 2.0; FleeSpeed = [double]$MOM_FLEE_SPEED; Angry = $false; SlapT = 0.0 }
    Play-Sfx 'MomComes'
}
# elle traverse l'écran en traînant le pas et te fait « chhhut » si tu es près ; elle file si elle est frappée ou si une patrouille arrive
function Update-Mom($dt) {
    $m = $ST.Mom
    if ($null -eq $m) {
        if (Test-SpawnDue 'MomT' $dt) { Spawn-Mom; $ST.MomT = Rand-Range $MOM_EVERY_MIN $MOM_EVERY_MAX }
        return
    }
    Tick-Actor $m $dt $(if ($m.Angry) { 9 } else { 3 })
    if ($m.SayCd -gt 0) { $m.SayCd -= $dt }
    if ($ST.Patrol.State -ne 'Idle' -and $m.State -eq 'Walk') { Send-Away $m 'Ça pue, on rentre !' (Get-PanicDir $m.X) }
    switch ($m.State) {
        'Walk' {
            $m.X += $m.Dir * $MOM_SPEED * $dt
            if ($m.SayCd -le 0 -and $ST.PState -ne 'Hidden' -and [math]::Abs($m.X - $ST.PX) -lt $MOM_SHUSH_DIST) {
                $m.SayCd = 6.0
                Set-Bubble $m $(if ($ST.PState -eq 'Bench') { 'Chhhut.. il dort, lui !' } else { 'Doucement, y a bébé !' }) $INTR_SAY_TIME
                Play-Sfx 'MomShush'
            }
            if (Test-OffScreen $m.X) { $ST.Mom = $null }
        }
        'Angry' {                                                   # le bébé pleure : elle fonce sur le joueur
            $m.Dir = Dir-To $m.X $ST.PX
            if ([math]::Abs($ST.PX - $m.X) -gt $MOM_SLAP_DIST) { $m.X += $m.Dir * $MOM_ANGRY_SPEED * $dt }
            else { Slap-Player $m }
        }
        'Slap' {                                                    # le coup est parti : elle reste une seconde sur place, puis file
            $m.SlapT -= $dt
            if ($m.SlapT -le 0) { $m.State = 'Leave'; $m.FleeSpeed = [double]$MOM_ESCAPE_SPEED }
        }
        'Leave' {
            $m.X += $m.FleeDir * $m.FleeSpeed * $dt
            if (Test-OffScreen $m.X) { $ST.Mom = $null; if ($m.Angry) { Stop-Sfx 'BabyCry' } }
        }
    }
}
# elle arrive au contact : coup au joueur (tombe du banc / par terre, perd de la réputation) ; le buisson protège
function Slap-Player($m) {
    $m.FleeDir = Dir-To $ST.PX $m.X                                # elle s'enfuit à l'opposé du joueur
    if ($ST.PState -eq 'Hidden') {
        $m.State = 'Leave'; $m.FleeSpeed = [double]$MOM_ESCAPE_SPEED
        Set-Bubble $m 'Il est où, ce lâche ?! Je reviendrai !' $INTR_FLEE_SAY_TIME
        return
    }
    Start-Fall (Dir-To $m.X $ST.PX) $MOM_SLAP_REP                  # le joueur est projeté à l'opposé de la maman
    $m.State = 'Slap'; $m.SlapT = [double]$MOM_SLAP_TIME
    Set-Bubble $m 'Brute ! On ne réveille pas un bébé !' $INTR_FLEE_SAY_TIME
    Add-Fx ('BAFFE ! -{0:0.#}' -f $MOM_SLAP_REP) $ST.FallX1 ($GND - 110) 1.4 '#ff5252'
    Add-Fx 'CLAC !' ($m.X + $m.Dir * 40) ($GND - 90) 0.8 '#ffd23f'
    Play-Sfx 'KnockDown'
}
# issue d'un défi (gagné, perdu ou refusé) près de la maman : le bébé se réveille et pleure, elle fonce sur le joueur
function Wake-Baby {
    $m = $ST.Mom
    if ($null -eq $m -or $m.State -ne 'Walk' -or $m.Hit) { return }
    if ([math]::Abs($m.X - $ST.PX) -gt $MOM_DUEL_DIST) { return }
    $m.State = 'Angry'; $m.Angry = $true; $m.Dir = Dir-To $m.X $ST.PX
    Set-Bubble $m 'Vous avez réveillé mon bébé !!' $INTR_SAY_TIME
    Add-Fx 'WAAAAH !' ($m.X + $m.Dir * 36) ($GND - 90) 1.8 '#ffb3c6'
    Play-Sfx 'BabyCry'
}
# martèler ESPACE (bras de fer) près de la maman : le bébé se réveille (une seule fois par défi)
function Mom-Noise($d) {
    $m = $ST.Mom
    if ($d.MomWoke -or $null -eq $m -or $m.State -ne 'Walk') { return }
    if ([math]::Abs($m.X - $ST.PX) -gt $MOM_NOISE_DIST) { return }
    $d.MomWoke = $true
    $ST.Rep -= $MOM_NOISE_REP
    Set-Bubble $m 'Chhhut ! Vous allez réveiller le bébé !' $INTR_SAY_TIME; $m.SayCd = 6.0
    Add-Fx ('CHHHUT ! -{0:0.#}' -f $MOM_NOISE_REP) $m.X ($GND - 110) 1.4 '#ff9f1c'
    Play-Sfx 'MomShush'
}

# ------------- Papa à poussette (AK-47 dans la poussette : le frapper = bonus)
function Spawn-Dad {
    $side = Get-SpawnSide
    $ST.Dad = @{ X = $side.X; Dir = $side.Dir; State = 'Walk'; Ph = 0.0; FleeDir = 1; Hit = $false; Bub = ''; BubT = 0.0; SayCd = 2.0 }
    Play-Sfx 'DadComes'
}
# même principe que la maman, mais il te lâche des répliques au lieu de te faire taire
function Update-Dad($dt) {
    $m = $ST.Dad
    if ($null -eq $m) {
        if (Test-SpawnDue 'DadT' $dt) { Spawn-Dad; $ST.DadT = Rand-Range $DAD_EVERY_MIN $DAD_EVERY_MAX }
        return
    }
    Tick-Actor $m $dt 3
    if ($m.SayCd -gt 0) { $m.SayCd -= $dt }
    if ($ST.Patrol.State -ne 'Idle' -and $m.State -eq 'Walk') { Send-Away $m 'Pas devant les flics, on rentre !' (Get-PanicDir $m.X) }
    switch ($m.State) {
        'Walk' {
            $m.X += $m.Dir * $DAD_SPEED * $dt
            if ($m.SayCd -le 0 -and $ST.PState -ne 'Hidden' -and [math]::Abs($m.X - $ST.PX) -lt $DAD_SAY_DIST) {
                $m.SayCd = 7.0
                Set-Bubble $m $DAD_SAY[$Rnd.Next(0, $DAD_SAY.Count)] $INTR_SAY_TIME
            }
            if (Test-OffScreen $m.X) { $ST.Dad = $null }
        }
        'Leave' {
            $m.X += $m.FleeDir * $DAD_FLEE_SPEED * $dt
            if (Test-OffScreen $m.X) { $ST.Dad = $null }
        }
    }
}

# -------------------------------------------- Gérard et son colis (bonus rare)
function Spawn-Gerard {
    $side = Get-SpawnSide
    $stop = $Rnd.Next($GERARD_STOP_MIN, $GERARD_STOP_MAX)
    $ST.Gerard = @{
        X = $side.X; Dir = $side.Dir; TargetX = [double]($BENCHX - $side.Dir * $stop)
        State = 'Walk'; T = [double]$GERARD_STAY; Ph = 0.0; Done = $false
        Bub = ''; BubT = 0.0; FleeDir = 1
    }
    Play-Sfx 'GerardComes'
}
function Gerard-Ready {
    $g = $ST.Gerard
    return ($null -ne $g -and $g.State -eq 'Wait' -and [math]::Abs($g.X - $ST.PX) -lt $GERARD_REACH)
}
function Receive-Parcel {
    $g = $ST.Gerard
    $g.Done = $true
    Send-Away $g 'Au top, chacal !' (Get-ExitDir $g.X)
    $ST.Score += $GERARD_SCORE
    Add-Fx ('COLIS REÇU ! +{0:N0}' -f $GERARD_SCORE) $g.X ($GND - 120) 1.8 '#ffd23f'
    Start-RepBoost
    Play-Sfx 'GerardDeliver'
}
# Walk -> Wait (il attend que le joueur réceptionne le colis) -> Leave
function Update-Gerard($dt) {
    $g = $ST.Gerard
    if ($null -eq $g) {
        if (Test-SpawnDue 'GerardT' $dt) { Spawn-Gerard; $ST.GerardT = Rand-Range $GERARD_EVERY_MIN $GERARD_EVERY_MAX }
        return
    }
    Tick-Actor $g $dt 8
    if ($ST.Patrol.State -ne 'Idle' -and $g.State -in 'Walk', 'Wait') { Send-Away $g 'Gros batard...' (Get-PanicDir $g.X) }
    switch ($g.State) {
        'Walk' {
            $g.X += $g.Dir * $GERARD_SPEED * $dt
            if (Test-Reached $g) {
                $g.State = 'Wait'; $g.X = $g.TargetX
                Set-Bubble $g 'Wesh, ton colis frère !' ($INTR_SAY_TIME + 1.0)
            }
        }
        'Wait' {
            $g.T -= $dt
            if ($g.T -le 0) { Send-Away $g 'Hé ben, j''le garde...' (Get-ExitDir $g.X) }
        }
        'Leave' {
            $g.X += $g.FleeDir * $GERARD_SPEED * 1.6 * $dt
            if (Test-OffScreen $g.X) { $ST.Gerard = $null }
        }
    }
}

# -------------------------------------------------------- Le poto Momo (allié)
function Spawn-Momo {
    $side = Get-SpawnSide
    $ST.Momo = @{
        X = $side.X; Dir = $side.Dir; TargetX = [double]($BENCHX - $side.Dir * $MOMO_SIT_OFFSET)
        State = 'Walk'; T = [double]$MOMO_STAY; Ph = 0.0; Chased = $false; ChaseCount = 0; ChaseT = [double]$MOMO_CHASE_DELAY
        Bub = ''; BubT = 0.0; FleeDir = 1; SmokeT = 0.0
    }
    Play-Sfx 'MomoComes'
}
# Walk -> Sit (il s'assoit, fume son pét' et chasse un intrus) -> Leave
function Update-Momo($dt) {
    $m = $ST.Momo
    if ($null -eq $m) {
        if (Test-SpawnDue 'MomoT' $dt) { Spawn-Momo; $ST.MomoT = Rand-Range $MOMO_EVERY_MIN $MOMO_EVERY_MAX }
        return
    }
    Tick-Actor $m $dt 8
    if ($ST.Patrol.State -ne 'Idle' -and $m.State -in 'Walk', 'Sit') { Send-Away $m 'Les keufs ! Je me tire !' (Get-PanicDir $m.X) }
    switch ($m.State) {
        'Walk' {
            $m.X += $m.Dir * $MOMO_SPEED * $dt
            if (Test-Reached $m) {
                $m.State = 'Sit'; $m.X = $m.TargetX
                Set-Bubble $m 'Wesh, je te garde la place !' ($INTR_SAY_TIME + 1.0)
                Play-Sfx 'Squat'
            }
        }
        'Sit' {
            $m.T -= $dt
            $sd = Dir-To $m.X $BENCHX
            $m.SmokeT -= $dt                                                       # il fume son pét'
            if ($m.SmokeT -le 0) {
                $m.SmokeT = $SMOKE_EVERY * 1.5
                Add-SmokePuff ($m.X + $sd * 19) ([double]($GND - 80))
            }
            if ($m.ChaseCount -lt $MOMO_CHASE_MAX) {
                $m.ChaseT -= $dt
                if ($m.ChaseT -le 0) {
                    $m.ChaseT = [double]$MOMO_CHASE_DELAY   # réarme le délai pour la chasse suivante
                    $best = $null; $bd = 100000.0
                    foreach ($i in $ST.Intr) {
                    if ($i.State -in 'Walk', 'Squat' -and $i.UntouchT -le 0 -and (Get-WalkProgress $i) -ge $MOMO_CHASE_MIN_PROGRESS) {
                        $dd = [math]::Abs($i.X - $m.X)
                        if ($dd -lt $bd) { $bd = $dd; $best = $i }
                    }
                }
                if ($null -ne $best) {
                    Make-Flee $best 'Momo ?! Pardon, je me casse !' (Dir-To $m.X $best.X)
                    Add-Fx 'DÉGAGE !' $best.X ($GND - 90) 0.8 '#ffd23f'
                    $m.ChaseCount++
                    $m.Chased = $true
                    Set-Bubble $m 'Dégage, c''est la place de mon poto !' $INTR_SAY_TIME
                    Play-Sfx 'MomoChase'
                    }
                }
            }
            if ($m.T -le 0) { Send-Away $m 'À plus, frérot !' (Get-ExitDir $m.X) }
        }
        'Leave' {
            $m.X += $m.FleeDir * $MOMO_SPEED * 1.4 * $dt
            if (Test-OffScreen $m.X) { $ST.Momo = $null }
        }
    }
}

# ----------------------------------------- Ados en scooter (ambiance + danger)
function Spawn-Scooter {
    $side = Get-SpawnSide
    $ST.Scooter = @{
        State = 'Warn'; T = [double]$SCOOTER_WARN_TIME; FromLeft = $side.FromLeft; Dir = $side.Dir
        X = [double]$(if ($side.FromLeft) { -90 } else { $SCW + 90 })
        Ph = 0.0; Hit = $false; FxT = 0.0
    }
    Play-Sfx 'ScooterPass'
}
# un scooter renverse le joueur debout sur sa trajectoire
function Knock-ByScooter($sc) {
    Start-Fall $sc.Dir $REP_SCOOTER_KNOCK
    $sc.Hit = $true
    Add-Fx 'BRRRAAAP !' $sc.X ($GND - 90) 0.8 '#ffd23f'
    Add-Fx ('RENVERSÉ ! -{0:0.#}' -f $REP_SCOOTER_KNOCK) $ST.FallX1 ($GND - 110) 1.4 '#ff5252'
    Play-Sfx 'ScooterHit'
}
function Update-Scooter($dt) {
    $sc = $ST.Scooter
    if ($null -eq $sc) {
        if (Test-SpawnDue 'ScooterT' $dt) { Spawn-Scooter; $ST.ScooterT = Rand-Range $SCOOTER_EVERY_MIN $SCOOTER_EVERY_MAX }
        return
    }
    $sc.Ph += $dt * 20
    switch ($sc.State) {
        'Warn' { $sc.T -= $dt; if ($sc.T -le 0) { $sc.State = 'Pass' } }
        'Pass' {
            $sc.X += $sc.Dir * $SCOOTER_SPEED * $dt
            $sc.FxT -= $dt
            if ($sc.FxT -le 0) {
                $sc.FxT = $SCOOTER_FX_EVERY
                Add-Fx $SCOOTER_FX_WORDS[$Rnd.Next(0, $SCOOTER_FX_WORDS.Count)] ($sc.X - $sc.Dir * 60) ($GND - 60) 0.6 '#ffa000'
            }
            if (-not $sc.Hit -and $ST.PState -eq 'Stand' -and $null -eq $ST.Duel -and [math]::Abs($sc.X - $ST.PX) -lt $SCOOTER_HIT_DIST) { Knock-ByScooter $sc }
            if (($sc.Dir -gt 0 -and $sc.X -gt $SCW + 100) -or ($sc.Dir -lt 0 -and $sc.X -lt -100)) { $ST.Scooter = $null }
        }
    }
}
# battle de rap : une note non jouée à temps est ratée ; quand toutes sont passées, on compte
function Update-Rap($d) {
    $el = $d.Max - $d.T
    $left = 0
    foreach ($nt in $d.Notes) {
        if ($nt.State -eq 'Wait') {
            if ($el -gt ($nt.At + $DUEL_RAP_WINDOW)) { $nt.State = 'Miss'; Play-Sfx 'RapMiss' }
            else { $left++ }
        }
    }
    if ($left -gt 0) { return }
    if ($d.Hits -ge $DUEL_RAP_NEED) {
        $d.Result = 'win'; $d.Msg = ('Flow : {0} / {1}. Il n''a rien à répondre !' -f $d.Hits, $DUEL_RAP_NOTES); Duel-Sound 'win'
    } else {
        $d.Result = 'lose'; $d.Msg = ('Flow : {0} / {1}. Il en fallait {2}.' -f $d.Hits, $DUEL_RAP_NOTES, $DUEL_RAP_NEED); Duel-Sound 'lose'
    }
    $d.ResT = $DUEL_RESULT_TIME
}

function Update-Duels($dt) {
    # déclenchement
    if ($null -eq $ST.Duel -and $ST.DuelCd -le 0 -and $ST.PState -ne 'Hidden' -and $ST.Patrol.State -eq 'Idle') {
        foreach ($i in $ST.Intr) {
            if ($i.WantsDuel -and -not $i.Dueled -and ($i.State -eq 'Walk' -or $i.State -eq 'Squat') -and [math]::Abs($i.X - $ST.PX) -lt $INTR_DUEL_TRIGGER_DIST) {
                Start-Duel $i; break
            }
        }
    }
    # défi en cours
    $d = $ST.Duel
    if ($null -eq $d) { return }
    if ($null -ne $d.Result) {
        $d.ResT -= $dt
        if ($d.ResT -le 0) { Finish-Duel }
    } else {
        $d.T -= $dt
        if ($d.Kind -eq 'rap') { Update-Rap $d }
        if ($null -eq $d.Result -and $d.T -le 0) { $d.Result = 'lose'; $d.Msg = 'Trop lent !'; $d.ResT = $DUEL_RESULT_TIME; Duel-Sound 'lose' }
    }
}

# victoire : atteindre $WIN_REP % de réputation et s'y maintenir $WIN_HOLD_TIME secondes (la moindre baisse annule le décompte)
function Win-Game([string]$kind = 'rep') {
    $ST.Mode = 'Win'; $ST.WinOn = $false; $ST.ReliefOn = $false; $ST.WinKind = $kind; $ST.WinAt = $ST.Time
    if ([int]$ST.Score -gt $ST.Best) { $ST.Best = [int]$ST.Score }
    $ST.Shake = $SHAKE_DEFEAT
    Stop-AllSfx
}
function Update-Win($dt) {
    # retourne $true si la partie est gagnée
    # 2e condition : $WIN_TIME_LIMIT secondes de partie (un frero prend la relève) ; alerte et musique de pré-victoire $WIN_RELIEF_WARN s avant
    $ST.ReliefOn = ($ST.Elapsed -ge ($WIN_TIME_LIMIT - $WIN_RELIEF_WARN))
    if ($ST.Elapsed -ge $WIN_TIME_LIMIT -and -not ($WIN_RELIEF_PAUSE_PATROL -and $ST.Patrol.State -ne 'Idle')) { Win-Game 'time'; return $true }
    # patrouille en cours (keufs ou dealers armés : alerte + recherche) : le décompte de réputation est simplement abandonné, sans message ni effet particulier
    if ($ST.Patrol.State -ne 'Idle') { $ST.WinOn = $false; return $false }
    $need = [math]::Min([double]$WIN_REP, [double]$REP_MAX) - 0.001       # petite tolérance : les flottants ne retombent pas toujours pile sur 100
    if ($ST.Rep -ge $need) {
        if (-not $ST.WinOn) {
            $ST.WinOn = $true; $ST.WinT = [double]$WIN_HOLD_TIME
            Add-Fx 'TIENS BON !' $ST.PX ($GND - 190) 1.6 '#ffd23f'
        } else {
            $ST.WinT -= $dt
            if ($ST.WinT -le 0) { Win-Game; return $true }
        }
    } elseif ($ST.WinOn) {
        $ST.WinOn = $false
        Set-Banner ('Réputation sous {0:0} % : décompte annulé !' -f $WIN_REP)
    }
    return $false
}

function Tick-PlayerTimers($dt) {              # durée du coup de poing et délai avant le suivant
    if ($ST.PunchT -gt 0) { $ST.PunchT -= $dt }
    if ($ST.PunchCd -gt 0) { $ST.PunchCd -= $dt }
}
function Update-Play($dt) {
    # défi en cours : tout le jeu est figé (intrus, patrouilles, apparitions, chrono de partie, décompte de victoire) ; seul le défi avance
    if ($DUEL_FREEZE_WORLD -and $null -ne $ST.Duel) {
        Tick-PlayerTimers $dt
        Update-Player $dt                            # termine une éventuelle chute en cours
        Update-Duels $dt
        [void](Test-Defeat)                          # un défi perdu peut avoir vidé la réputation
        return
    }
    # relève (décompte final des 5 minutes) reportée tant qu'une patrouille est en cours : le chrono de partie est gelé, donc le décompte aussi
    $wasHeld = [bool]$ST.ReliefHeld
    $ST.ReliefHeld = ($WIN_RELIEF_PAUSE_PATROL -and $ST.Patrol.State -ne 'Idle' -and $ST.Elapsed -ge ($WIN_TIME_LIMIT - $WIN_RELIEF_WARN))
    if ($ST.ReliefHeld -and -not $wasHeld) { Set-Banner 'Le frero attend que ça se calme : relève reportée !' }
    if (-not $ST.ReliefHeld) { $ST.Elapsed += $dt }
    Tick-PlayerTimers $dt
    if ($ST.DuelCd -gt 0) { $ST.DuelCd -= $dt }

    Update-Player $dt
    Update-Reputation $dt
    if (Test-Defeat) { return }
    if (Update-Win $dt) { return }
    if (Update-Patrol $dt) { return }
    Update-Spawns $dt
    Update-Intruders $dt
    Update-Dealer $dt
    Update-Mom $dt
    Update-Dad $dt
    Update-Drops $dt
    Update-Gerard $dt
    Update-Momo $dt
    Update-Scooter $dt
    Update-Duels $dt
    [void](Test-Defeat)                          # un défi perdu peut avoir vidé la réputation
}

function Update($dt) {
    $ST.Time += $dt
    if ($ST.Shake -gt 0) { $ST.Shake -= $dt }
    if ($ST.BannerT -gt 0) { $ST.BannerT -= $dt }
    Update-Fx $dt
    try { Update-Ambient $dt } catch { $ST.Err = 'Ambiance : ' + $_.Exception.Message }      # ciel, fenêtres, voitures (une erreur ici ne doit jamais bloquer le jeu)
    switch ($ST.Mode) {
        'Menu' { Update-Smoke $dt $true }
        'Play' { if (-not $ST.Paused) { Update-Play $dt; Update-Smoke $dt $true } }
        'Dead' { Update-Dead $dt; Update-Smoke $dt $false }
        'Win'  { Update-Smoke $dt $true }
    }
}

# ==========================================================================
#  DÉCOR ET AMBIANCE  -  ciel dynamique, immeubles, fenêtres, circulation
# ==========================================================================
function Quantize-Alpha($a) { return [int][math]::Min(255.0, [math]::Round([double]$a / 8) * 8) }      # alpha quantifié : borne le nombre de pinceaux en cache
function Lerp-Int($p, $q, $u) { return [int][math]::Round([double]$p + ([double]$q - [double]$p) * $u) }

# état du ciel à l'instant $e (secondes de partie) : couleurs haut / horizon, lueur, niveau de nuit
function Get-SkyState([double]$e) {
    $f = Clamp ($e / [math]::Max(1.0, [double]$SKY_DURATION_SEC)) 0 1
    $n = $SKY_KEYS.Count
    $i = 0
    while ($i -lt ($n - 2) -and $f -gt $SKY_KEYS[$i + 1].T) { $i++ }
    $a = $SKY_KEYS[$i]; $b = $SKY_KEYS[$i + 1]
    $u = Clamp (($f - $a.T) / [math]::Max(0.0001, ($b.T - $a.T))) 0 1
    $u = $u * $u * (3 - 2 * $u)
    $top = [System.Drawing.Color]::FromArgb((Lerp-Int $a.Top[0] $b.Top[0] $u), (Lerp-Int $a.Top[1] $b.Top[1] $u), (Lerp-Int $a.Top[2] $b.Top[2] $u))
    $bot = [System.Drawing.Color]::FromArgb((Lerp-Int $a.Bot[0] $b.Bot[0] $u), (Lerp-Int $a.Bot[1] $b.Bot[1] $u), (Lerp-Int $a.Bot[2] $b.Bot[2] $u))
    return @{ Top = $top; Bot = $bot; Glow = [double]($a.Glow + ($b.Glow - $a.Glow) * $u); Night = [double]($a.Night + ($b.Night - $a.Night) * $u) }
}

# ciel + lueur d'horizon + étoiles + lune, puis immeubles / route par-dessus : recomposé seulement quand le ciel ou une fenêtre a changé
function Render-Backdrop {
    $g = $script:BackG
    $k = Get-SkyState $ST.Elapsed
    $AMB.Night = $k.Night; $AMB.SkyAt = [double]$ST.Elapsed
    $g.ResetTransform()
    $g.ScaleTransform([single]$VS, [single]$VS)
    $g.SetClip((New-Object System.Drawing.RectangleF(0, 0, $SCW, $GND)))
    $rect = New-Object System.Drawing.Rectangle(0, 0, $SCW, $GND)
    $sky = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $k.Top, $k.Bot, 90.0)
    $g.FillRectangle($sky, $rect); $sky.Dispose()
    $ga = [int]($k.Glow * $SKY_GLOW_ALPHA)
    if ($ga -gt 0) {
        $AMB.GlowBrush.CenterColor = [System.Drawing.Color]::FromArgb($ga, $SKY_GLOW_RGB[0], $SKY_GLOW_RGB[1], $SKY_GLOW_RGB[2])
        $g.FillRectangle($AMB.GlowBrush, 0, 0, $SCW, $GND)
    }
    $sa = 210 * (0.2 + 0.8 * $k.Night)
    $bs = @((Br '#ffffff' (Quantize-Alpha $sa)), (Br '#ffffff' (Quantize-Alpha ($sa * 0.7))), (Br '#ffffff' (Quantize-Alpha ($sa * 0.45))))
    foreach ($s in $AMB.Stars) { $g.FillEllipse($bs[$s[2]], $s[0], $s[1], 2, 2) }
    $ma = Quantize-Alpha (255 * (0.35 + 0.65 * $k.Night))
    $g.FillEllipse((Br '#fff6d6' $ma), ($SCW - 130), 40, 56, 56)
    $g.FillEllipse((Br '#eadfb2' $ma), ($SCW - 110), 58, 12, 12)
    $g.ResetClip()
    $g.ResetTransform()
    $g.DrawImage($script:CityBmp, 0, 0, [int]$WINW, [int]$WINH)       # immeubles + route, pré-rendus 1:1 en pixels réels
    $AMB.Dirty = $false
}

# repeint une fenêtre dans la couche des immeubles (état définitif : sombre ou allumée)
function Paint-Window($w, $lit) {
    $g = $script:CityG
    $g.FillRectangle((Br '#2b2150'), $w.X, $w.Y, 10, 14)
    if ($lit) { $g.FillRectangle((Br '#ffd166' 230), $w.X, $w.Y, 10, 14) }
}

function Build-Background {
    $fmt = [System.Drawing.Imaging.PixelFormat]::Format32bppPArgb
    $AMB.Wins.Clear(); $AMB.Stars.Clear(); $AMB.Tr.Clear()

    # étoiles (positions fixes ; leur opacité suit le niveau de nuit)
    $r2 = New-Object System.Random 11
    for ($k = 0; $k -lt 70; $k++) {
        $sx = $r2.Next(0, $SCW); $sy = $r2.Next(0, 230)
        $cl = 2; if ($sy -lt 80) { $cl = 0 } elseif ($sy -lt 160) { $cl = 1 }
        [void]$AMB.Stars.Add(@($sx, $sy, $cl))
    }

    # couche des immeubles + route (transparente au-dessus : le ciel dynamique passe derrière)
    $script:CityBmp = New-Object System.Drawing.Bitmap([int]$WINW, [int]$WINH, $fmt)
    $script:CityG = [System.Drawing.Graphics]::FromImage($script:CityBmp)
    $b = $script:CityG
    $b.SmoothingMode = 'AntiAlias'
    $b.TextRenderingHint = 'AntiAlias'
    $b.ScaleTransform([single]$VS, [single]$VS)

    # barres HLM (même skyline qu'avant : le tirage aléatoire est consommé à l'identique)
    $r2 = New-Object System.Random 7
    $tx = -15; $ti = 0
    $lit0 = 0
    while ($tx -lt $SCW) {
        $tw = $r2.Next(78, 104); $th = $r2.Next(170, 340); $top = $GND - $th
        $b.FillRectangle((Br '#1a1330'), $tx, $top, $tw, $th)
        $b.FillRectangle((Br '#241a44'), $tx, $top, 5, $th)
        for ($wy = $top + 14; $wy -lt $GND - 20; $wy += 26) {
            for ($wx = $tx + 12; $wx -lt $tx + $tw - 14; $wx += 22) {
                $isLit = ($r2.NextDouble() -lt 0.3)
                if (($wy + 14) -gt ($ROAD_TOP - 4)) { continue }       # fenêtre cachée par la route : pas dessinée
                $w = @{ X = $wx; Y = $wy; On = $isLit; Lvl = 0.0; Tr = $false }
                if ($isLit) { $w.Lvl = 1.0; $lit0++ }
                [void]$AMB.Wins.Add($w)
                Paint-Window $w $isLit
            }
        }
        if ($ti -eq 2) {
            $b.FillRectangle((Br '#111111'), ($tx + 2), ($top - 24), ($tw - 4), 20)
            Draw-Text $b 'CITÉ MIMOSAS' $fXs (Br '#ff4fd8') ($tx + 2) ($top - 24) ($tw - 4) 20
        }
        $tx += $tw + $r2.Next(4, 14); $ti++
    }
    $AMB.LitCount = $lit0

    # route (les voitures y roulent, devant les immeubles) puis bande d'herbe jusqu'au trottoir
    $b.FillRectangle((Br '#2a2736'), 0, $ROAD_TOP, $SCW, ($ROAD_BOT - $ROAD_TOP))
    $b.FillRectangle((Br '#4a4460'), 0, $ROAD_TOP, $SCW, 3)
    $b.FillRectangle((Br '#6a6a7e'), 0, ($ROAD_BOT - 3), $SCW, 3)
    $b.FillRectangle((Br '#24422b'), 0, $ROAD_BOT, $SCW, ($GND - $ROAD_BOT))
    $b.FillRectangle((Br '#2f5636'), 0, $ROAD_BOT, $SCW, 3)
    $r3 = New-Object System.Random 21
    for ($k = 0; $k -lt 110; $k++) {
        $gx0 = $r3.Next(0, $SCW); $gy0 = $r3.Next(($ROAD_BOT + 4), ($GND - 1)); $gh = $r3.Next(3, 7)
        $b.DrawLine((Pn '#3f7142' 1), $gx0, $gy0, ($gx0 + $r3.Next(-2, 3)), ($gy0 - $gh))
    }

    # couche d'avant-plan (transparente) : trottoir, lampadaire, poubelle, banc ; dessinée par-dessus les voitures
    $script:FrontBmp = New-Object System.Drawing.Bitmap([int]$WINW, [int]$WINH, $fmt)
    $f = [System.Drawing.Graphics]::FromImage($script:FrontBmp)
    $f.SmoothingMode = 'AntiAlias'
    $f.TextRenderingHint = 'AntiAlias'
    $f.ScaleTransform([single]$VS, [single]$VS)
    $b = $f

    # trottoir
    $b.FillRectangle((Br '#3b3b4a'), 0, $GND, $SCW, ($SCH - $GND))
    $b.FillRectangle((Br '#5a5a6c'), 0, $GND, $SCW, 12)
    for ($k = 0; $k -lt 14; $k++) {
        $cx = $r2.Next(0, $SCW); $cy = $r2.Next($GND + 20, $SCH - 10)
        $b.DrawLine((Pn '#2a2a36' 2), $cx, $cy, ($cx + $r2.Next(-30, 30)), ($cy + $r2.Next(-6, 6)))
    }
    Draw-Text $b 'Thug life, bro!' $fLg (Br '#ff4fd8' 150) 500 ($GND + 60) 380 50

    # lampadaire
    $b.FillEllipse((Br '#ffe9a8' 40), 255, ($GND - 215), 100, 100)
    $b.FillRectangle((Br '#1c1c24'), 300, ($GND - 170), 6, 170)
    $b.FillRectangle((Br '#1c1c24'), 285, ($GND - 172), 30, 6)
    $b.FillEllipse((Br '#fff3c4'), 292, ($GND - 166), 16, 10)

    # poubelle
    $b.FillRectangle((Br '#4d5b4f'), 130, ($GND - 44), 36, 44)
    $b.FillRectangle((Br '#3a463c'), 126, ($GND - 50), 44, 8)

    # banc
    $b.FillRectangle((Br '#2b2118'), ($BENCHX - 65), ($GND - 25), 8, 25)
    $b.FillRectangle((Br '#2b2118'), ($BENCHX + 57), ($GND - 25), 8, 25)
    $b.FillRectangle((Br '#2b2118'), ($BENCHX - 70), ($GND - 66), 6, 40)
    $b.FillRectangle((Br '#2b2118'), ($BENCHX + 64), ($GND - 66), 6, 40)
    $b.FillRectangle((Br '#8b5a2b'), ($BENCHX - 75), ($GND - 66), 150, 7)
    $b.FillRectangle((Br '#8b5a2b'), ($BENCHX - 75), ($GND - 56), 150, 7)
    $b.FillRectangle((Br '#a06a33'), ($BENCHX - 75), ($GND - 32), 150, 8)
    $b.DrawRectangle((Pn '#4a3016' 1), ($BENCHX - 75), ($GND - 32), 150, 8)

    # arbre planté dans l'herbe, derrière le banc (les voitures passent derrière lui, les personnages devant)
    $tcx = 650
    $b.FillEllipse((Br '#000000' 70), ($tcx - 32), ($GND - 9), 64, 9)
    $b.FillRectangle((Br '#3b2a1e'), ($tcx - 6), ($GND - 78), 12, 74)
    $b.FillRectangle((Br '#4a3626'), ($tcx - 6), ($GND - 78), 4, 74)
    $b.DrawLine((Pn '#3b2a1e' 4), $tcx, ($GND - 60), ($tcx - 22), ($GND - 92))
    $b.DrawLine((Pn '#3b2a1e' 4), $tcx, ($GND - 66), ($tcx + 24), ($GND - 98))
    $b.FillEllipse((Br '#1a3f28'), ($tcx - 64), ($GND - 138), 78, 62)
    $b.FillEllipse((Br '#1f4a30'), ($tcx - 50), ($GND - 168), 100, 84)
    $b.FillEllipse((Br '#245437'), ($tcx - 6), ($GND - 142), 70, 60)
    $b.FillEllipse((Br '#2b6140' 190), ($tcx - 28), ($GND - 162), 52, 38)
    $f.Dispose()
    $script:FrontY0 = [int][math]::Floor(($GND - 216) * $VS)                  # seule la partie basse de la couche d'avant-plan est recopiée
    $script:FrontDest = New-Object System.Drawing.Rectangle(0, $script:FrontY0, [int]$WINW, ([int]$WINH - $script:FrontY0))

    # lueur d'horizon (pinceau dégradé créé une fois ; seule sa couleur centrale change)
    $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
    $gp.AddEllipse([single]($SCW * $SKY_GLOW_X - 560), [single]($GND - 250), [single]1120, [single]500)
    $AMB.GlowBrush = New-Object System.Drawing.Drawing2D.PathGradientBrush($gp)
    $AMB.GlowBrush.SurroundColors = [System.Drawing.Color[]]@([System.Drawing.Color]::FromArgb(0, $SKY_GLOW_RGB[0], $SKY_GLOW_RGB[1], $SKY_GLOW_RGB[2]))

    # fond composé (ciel + immeubles + route), redessiné par Render-Backdrop
    $script:BackBmp = New-Object System.Drawing.Bitmap([int]$WINW, [int]$WINH, $fmt)
    $script:BackG = [System.Drawing.Graphics]::FromImage($script:BackBmp)
    $script:BackG.SmoothingMode = 'AntiAlias'
    $AMB.Dirty = $true
    return $script:BackBmp
}

# -------------------------------------------------------- Ambiance (animation)
function Reset-Ambient {
    $AMB.Dirty = $true; $AMB.SkyAt = -999.0
    $AMB.WinT = Rand-Range 0.5 2.0
    $AMB.CarT = @((Rand-Range 0.3 1.5), (Rand-Range 0.3 1.5))
    if ($AMB.Cars.Count -eq 0) { Init-Cars }           # la circulation continue d'une partie à l'autre
}

# une fenêtre au hasard s'allume ou s'éteint (plus d'allumages à mesure que la nuit tombe)
function Toggle-RandomWindow {
    $n = $AMB.Wins.Count
    if ($n -eq 0) { return }
    $target = $LIGHT_LIT_DAY + ($LIGHT_LIT_NIGHT - $LIGHT_LIT_DAY) * $AMB.Night
    $pOn = Clamp (0.5 + ($target - $AMB.LitCount / $n) * 2.5) 0.1 0.9
    $wantOn = ($Rnd.NextDouble() -lt $pOn)
    for ($try = 0; $try -lt 40; $try++) {
        $w = $AMB.Wins[$Rnd.Next(0, $n)]
        if ($w.Tr -or ($w.On -eq $wantOn)) { continue }
        $w.Tr = $true; $w.On = $wantOn
        if ($wantOn) { $w.Lvl = 0.0; $AMB.LitCount++ } else { $w.Lvl = 1.0; $AMB.LitCount-- }
        [void]$AMB.Tr.Add($w)
        break
    }
}

function Update-Lights($dt) {
    for ($k = $AMB.Tr.Count - 1; $k -ge 0; $k--) {
        $w = $AMB.Tr[$k]
        $done = $false
        if ($w.On) { $w.Lvl += $dt / $LIGHT_FADE_SEC; if ($w.Lvl -ge 1.0) { $w.Lvl = 1.0; $done = $true } }
        else       { $w.Lvl -= $dt / $LIGHT_FADE_SEC; if ($w.Lvl -le 0.0) { $w.Lvl = 0.0; $done = $true } }
        if ($done) {
            $w.Tr = $false
            Paint-Window $w $w.On
            $AMB.Tr.RemoveAt($k)
            $AMB.Dirty = $true
        }
    }
    $AMB.WinT -= $dt
    if ($AMB.WinT -le 0) { $AMB.WinT = Rand-Range $LIGHT_EVENT_MIN $LIGHT_EVENT_MAX; Toggle-RandomWindow }
}

# fondu des fenêtres en transition (dessiné chaque image par-dessus le fond composé)
function Draw-WindowFades($gx) {
    foreach ($w in $AMB.Tr) {
        if ($w.On) { $gx.FillRectangle((Br '#ffd166' (Quantize-Alpha (230 * $w.Lvl))), $w.X, $w.Y, 10, 14) }
        else       { $gx.FillRectangle((Br '#2b2150' (Quantize-Alpha (255 * (1.0 - $w.Lvl)))), $w.X, $w.Y, 10, 14) }
    }
}

function Car-HalfW($c) { return [double]($CAR_TYPES[$c.Type].W * $CAR_LANE_SCALE[$c.Lane] / 2.0) }

function Pick-CarType {
    $tot = 0.0
    foreach ($t in $CAR_TYPES) { $tot += $t.Wt }
    $r = $Rnd.NextDouble() * $tot
    for ($i = 0; $i -lt $CAR_TYPES.Count; $i++) { $r -= $CAR_TYPES[$i].Wt; if ($r -le 0) { return $i } }
    return 0
}

# nouvelle voiture sur la voie $lane (0 = fond, roule vers la gauche ; 1 = proche, roule vers la droite) ; $x $null = au bord de l'écran
function New-Car($lane, $x, $vcap) {
    $ti = Pick-CarType
    $t = $CAR_TYPES[$ti]
    $dir = [int]$CAR_LANE_DIR[$lane]
    $v = (Rand-Range $CAR_SPEED_MIN $CAR_SPEED_MAX) * $t.VMul * $CAR_LANE_SPEED[$lane]
    if ($null -ne $vcap -and $v -gt $vcap) { $v = [double]$vcap }
    $hw = $t.W * $CAR_LANE_SCALE[$lane] / 2.0
    if ($null -eq $x) { if ($dir -gt 0) { $x = -$hw - 20 } else { $x = $SCW + $hw + 20 } }
    return @{ Lane = $lane; Dir = $dir; X = [double]$x; V = [double]$v; Type = $ti; Col = $t.Cols[$Rnd.Next(0, $t.Cols.Count)] }
}

# tente de faire entrer une voiture : refusé si la précédente est trop proche ; jamais plus rapide que celle qui la précède (pas de collision)
function Try-SpawnCar($lane) {
    $car = New-Car $lane $null $null
    $near = $null; $nd = 1e9
    foreach ($c in $AMB.Cars) {
        if ($c.Lane -ne $lane) { continue }
        $d = ($c.X - $car.X) * $car.Dir
        if ($d -lt $nd) { $nd = $d; $near = $c }
    }
    if ($null -ne $near) {
        if ($nd -lt ((Car-HalfW $near) + (Car-HalfW $car) + $CAR_MIN_GAP)) { return $false }
        if ($near.V -lt $car.V) { $car.V = $near.V }
    }
    [void]$AMB.Cars.Add($car)
    return $true
}

# circulation déjà en place au lancement (de l'avant vers l'arrière, chaque voiture au plus aussi rapide que celle de devant)
function Init-Cars {
    $AMB.Cars.Clear()
    foreach ($lane in 0, 1) {
        $dir = [int]$CAR_LANE_DIR[$lane]
        if ($dir -gt 0) { $x = Rand-Range ($SCW * 0.55) ($SCW * 0.9) } else { $x = Rand-Range ($SCW * 0.1) ($SCW * 0.45) }
        $vcap = $null
        $n = $Rnd.Next(2, 4)
        for ($i = 0; $i -lt $n; $i++) {
            if ($x -gt -20 -and $x -lt ($SCW + 20)) {
                $car = New-Car $lane $x $vcap
                [void]$AMB.Cars.Add($car)
                $vcap = $car.V
            }
            $x -= $dir * (Rand-Range 240 400)
        }
    }
}

function Update-Cars($dt) {
    for ($k = $AMB.Cars.Count - 1; $k -ge 0; $k--) {
        $c = $AMB.Cars[$k]
        $c.X += $c.Dir * $c.V * $dt
        $m = (Car-HalfW $c) + 30
        if ($c.X -lt (-$m) -or $c.X -gt ($SCW + $m)) { $AMB.Cars.RemoveAt($k) }
    }
    for ($lane = 0; $lane -lt $CAR_LANE_Y.Count; $lane++) {
        $AMB.CarT[$lane] -= $dt
        if ($AMB.CarT[$lane] -le 0) {
            if (Try-SpawnCar $lane) { $AMB.CarT[$lane] = Rand-Range $CAR_SPAWN_MIN $CAR_SPAWN_MAX } else { $AMB.CarT[$lane] = 0.35 }
        }
    }
}

# l'ambiance s'arrête avec la pause ; le ciel suit le chrono de partie ($ST.Elapsed), donc se fige avec lui
function Update-Ambient($dt) {
    if ($ST.Paused) { return }
    if ([math]::Abs([double]$ST.Elapsed - [double]$AMB.SkyAt) -ge $SKY_REFRESH_SEC) { $AMB.Dirty = $true }
    Update-Lights $dt
    Update-Cars $dt
}

# polygones de véhicules précalculés (repère local : sol en y = 0, avant vers +x ; le dessin applique échelle et miroir)
function New-PointArray([double[]]$v) {
    $n = [int]($v.Count / 2)
    $o = New-Object 'System.Drawing.PointF[]' $n
    for ($k = 0; $k -lt $n; $k++) { $o[$k] = New-Object System.Drawing.PointF([single]$v[2 * $k], [single]$v[2 * $k + 1]) }
    return , $o
}
function Build-CarShapes {
    foreach ($t in $CAR_TYPES) {
        $h = $t.W / 2.0; $nh = -$h
        $yb = -4.0; $bt = -(4.0 + $t.BH); $m1 = -1.0
        if ($t.Kind -eq 'car') {
            $t.Body = New-PointArray @($nh, $yb, $nh, ($bt + 3), ($nh + 3), $bt, ($h - 3), $bt, $h, ($bt + 3), $h, $yb)
            $x0 = $nh + $t.W * $t.C0; $x1 = $nh + $t.W * $t.C1; $ct = $bt - $t.CH
            $t.Cab = New-PointArray @($x0, $bt, ($x0 + $t.SR), $ct, ($x1 - $t.SF), $ct, $x1, $bt)
            $t.Win = New-PointArray @(($x0 + 3), ($bt - 1.5), ($x0 + $t.SR + 2.5), ($ct + 2.5), ($x1 - $t.SF - 1), ($ct + 2.5), ($x1 - 3.5), ($bt - 1.5))
            $t.PX = ($x0 + $x1) / 2.0; $t.PB = $bt - 1.5; $t.PT = $ct + 2.5
            $t.LY = $bt + 3.0
        } elseif ($t.Kind -eq 'van') {
            $t.Body = New-PointArray @($nh, $yb, $nh, $bt, ($h - 16), $bt, ($h - 3), ($bt + 11), $h, ($bt + 13), $h, $yb)
            $t.Win = New-PointArray @(($h - 27), ($bt + 3), ($h - 15), ($bt + 3), ($h - 5), ($bt + 11), ($h - 27), ($bt + 11))
            $t.LY = $bt + 14.0
        } else {
            $t.Body = New-PointArray @($nh, $yb, $nh, ($bt + 3), ($nh + 3), $bt, ($h - 3), $bt, $h, ($bt + 4), $h, $yb)
            $t.LY = $bt + 20.0
        }
        $t.BT = $bt
        $t.Beam = New-PointArray @($h, $t.LY, ($h + 90), ($t.LY + 12), ($h + 90), $m1, $h, ($t.LY + 4))
    }
}
Build-CarShapes

function Draw-Car($gx, $c) {
    $t = $CAR_TYPES[$c.Type]
    $sc = [double]$CAR_LANE_SCALE[$c.Lane]
    $h = $t.W / 2.0; $nh = -$h; $bt = $t.BT
    $s = $gx.Save()
    $gx.TranslateTransform([single]$c.X, [single]$CAR_LANE_Y[$c.Lane])
    $gx.ScaleTransform([single]($sc * $c.Dir), [single]$sc)          # échelle négative en X = miroir (voiture qui roule vers la gauche)
    $gx.FillEllipse((Br '#000000' 80), $nh, -3, $t.W, 7)
    if ($AMB.Night -gt 0.3) { $gx.FillPolygon((Br '#ffe9a8' (Quantize-Alpha ($AMB.Night * 80))), $t.Beam) }
    $gx.FillPolygon((Br $c.Col), $t.Body)
    $gx.FillRectangle((Br '#000000' 56), $nh, -7, $t.W, 3)
    if ($t.Kind -eq 'car') {
        $gx.FillPolygon((Br $c.Col), $t.Cab)
        $gx.FillPolygon((Br '#1b2a44'), $t.Win)
        $gx.DrawLine((Pn $c.Col 2), [single]$t.PX, [single]$t.PB, [single]$t.PX, [single]$t.PT)
    } elseif ($t.Kind -eq 'van') {
        $gx.FillPolygon((Br '#1b2a44'), $t.Win)
        $gx.FillRectangle((Br '#d62828' 200), ($nh + 4), ($bt + 14), ($t.W - 34), 3)
    } else {
        for ($k = 0; $k -lt 6; $k++) { $gx.FillRectangle((Br '#1b2a44'), ($nh + 8 + $k * 17), ($bt + 5), 13, 11) }
        $gx.FillRectangle((Br '#1b2a44'), ($h - 24), ($bt + 5), 9, 22)
        $gx.FillRectangle((Br '#1b2a44'), ($h - 12), ($bt + 5), 9, 13)
        $gx.FillRectangle((Br '#000000' 50), $nh, ($bt + 19), $t.W, 2)
    }
    foreach ($wx in ($nh + $t.W * 0.22), ($nh + $t.W * 0.78)) {
        $gx.FillEllipse((Br '#0d0d12'), ($wx - 6), -12, 12, 12)
        $gx.FillEllipse((Br '#9aa0a6'), ($wx - 2.5), -8.5, 5, 5)
    }
    $gx.FillRectangle((Br '#fff2b0'), ($h - 3), $t.LY, 3, 4)
    $gx.FillRectangle((Br '#e63946'), $nh, $t.LY, 2.5, 4)
    if ($AMB.Night -gt 0.3) { $gx.FillEllipse((Br '#ffe9a8' 60), ($h - 6), ($t.LY - 4), 12, 12) }
    $gx.Restore($s)
}

function Draw-Cars($gx) {
    foreach ($c in $AMB.Cars) { if ($c.Lane -eq 0) { Draw-Car $gx $c } }                    # voie du fond
    $gx.FillRectangle((Br '#3a3650'), 0, $ROAD_MEDIAN_Y, $SCW, 10)                          # muret central : cache le bas des voitures du fond
    $gx.FillRectangle((Br '#6a6682'), 0, $ROAD_MEDIAN_Y, $SCW, 2)
    for ($mx = 30; $mx -lt $SCW; $mx += 80) { $gx.FillRectangle((Br '#2a2740'), $mx, ($ROAD_MEDIAN_Y + 2), 2, 8) }
    foreach ($c in $AMB.Cars) { if ($c.Lane -eq 1) { Draw-Car $gx $c } }                    # voie proche, par-dessus
}

# ==========================================================================
#  DESSIN  -  personnages, HUD, défis, écrans (Draw-Scene = point d'entrée)
# ==========================================================================
# couvre-chef et œil d'un personnage ; $py = ligne de sol équivalente (pour un personnage assis : $hy + 20)
function Draw-Headgear($gx, $x, $py, $col, $dir, $hat) {
    $bx = if ($dir -gt 0) { 2 } else { -14 }
    switch ($hat) {
        'cap'    { $gx.FillRectangle((Br $col), ($x - 10), ($py - 80), 20, 8); $gx.FillRectangle((Br $col), ($x + $bx), ($py - 74), 12, 3) }
        'bun'    { $gx.FillEllipse((Br '#d0d0d0'), ($x - 10), ($py - 80), 20, 12); $gx.FillEllipse((Br '#d0d0d0'), ($x - 4), ($py - 89), 9, 9) }
        'beanie' { $gx.FillRectangle((Br '#e63946'), ($x - 10), ($py - 81), 20, 10) }
        'band'   { $gx.FillRectangle((Br '#e63946'), ($x - 9), ($py - 72), 18, 4) }
        'beret'  { $gx.FillEllipse((Br '#1d3557'), ($x - 12), ($py - 82), 24, 9); $gx.FillRectangle((Br '#1d3557'), ($x - 1), ($py - 86), 3, 5) }
        'hair'   { $gx.FillEllipse((Br '#6b3e26'), ($x - 11), ($py - 80), 22, 13); $gx.FillEllipse((Br '#6b3e26'), ($x - $dir * 12 - 3), ($py - 74), 7, 16) }
    }
    $gx.FillEllipse((Br '#000000'), ($x + $dir * 3 - 1), ($py - 68), 3, 3)
}
# personnage debout qui marche ($moving) ou attend
function Draw-Person($gx, $x, $py, $col, $dir, $ph, $moving, $hat, $skin, $pants) {
    $swing = 0; if ($moving) { $swing = [math]::Sin($ph * 2) * 7 }
    $gx.DrawLine((Pn $pants 6), ($x - 4), ($py - 24), ($x - 4 + $swing), $py)
    $gx.DrawLine((Pn $pants 6), ($x + 4), ($py - 24), ($x + 4 - $swing), $py)
    $gx.FillRectangle((Br $col), ($x - 10), ($py - 54), 20, 31)
    $gx.DrawLine((Pn $col 5), $x, ($py - 50), ($x + $dir * 8 + $swing * 0.4), ($py - 30))
    if ($hat -eq 'hood') {
        $gx.FillEllipse((Br $col), ($x - 13), ($py - 80), 26, 26)
        $gx.FillEllipse((Br $skin), ($x - 7 + $dir * 3), ($py - 75), 13, 15)
    } else {
        $gx.FillEllipse((Br $skin), ($x - 9), ($py - 76), 18, 20)
    }
    Draw-Headgear $gx $x $py $col $dir $hat
}
function Draw-Cop($gx, $x, $py, $dir, $ph, $moving) {
    Draw-Person $gx $x $py '#1d3f8f' $dir $ph $moving 'cap' '#f1c27d' '#10224d'
    $gx.FillEllipse((Br '#ffd700'), ($x + $dir * 2 - 3), ($py - 46), 6, 6)
    $gx.DrawLine((Pn '#111111' 3), ($x + $dir * 8), ($py - 36), ($x + $dir * 22), ($py - 28))
    $flip = ([math]::Floor($ST.Time * 5) % 2) -eq 0
    $lc = if ($flip) { '#ff1744' } else { '#2979ff' }
    $gx.FillRectangle((Br $lc), ($x - 5), ($py - 85), 10, 5)
}
$BubbleSizes = @{}                             # texte -> taille mesurée (MeasureString coûte cher : mesuré une seule fois par texte)
# nom sous un personnage
function Draw-NameTag($gx, $x, [string]$text, $hex = '#ffffff', $alpha = 220) {
    Draw-Text $gx $text $fXs (Br $hex $alpha) ($x - 60) ($GND + 4) 120 14
}
# bulle de dialogue d'un personnage ($o.Bub / $o.BubT) au-dessus de lui, à la hauteur $yb
function Draw-ActorBubble($gx, $o, $yb) {
    if ($o.BubT -gt 0 -and $o.Bub) { Draw-Bubble $gx $o.X $yb $o.Bub }
}
function Draw-Bubble($gx, $x, $yb, $text) {
    $sz = $BubbleSizes[$text]
    if ($null -eq $sz) { $sz = $gx.MeasureString($text, $fSm); $BubbleSizes[$text] = $sz }
    $bw = [math]::Ceiling($sz.Width) + 14; $bh = [math]::Ceiling($sz.Height) + 6
    $bx = Clamp ($x - $bw / 2) 4 ($SCW - $bw - 4)
    $by = $yb - $bh
    $gx.FillRectangle((Br '#ffffff' 238), $bx, $by, $bw, $bh)
    $gx.DrawRectangle((Pn '#111111' 2), $bx, $by, $bw, $bh)
    $gx.DrawString($text, $fSm, (Br '#111111'), [single]($bx + 7), [single]($by + 3))
}
function Draw-Bush($gx) {
    $b = $BUSHX; $g0 = $GND
    $gx.FillEllipse((Br '#1f5d2a'), ($b - 62), ($g0 - 62), 70, 62)
    $gx.FillEllipse((Br '#256f31'), ($b - 30), ($g0 - 88), 80, 88)
    $gx.FillEllipse((Br '#1f5d2a'), ($b + 10), ($g0 - 60), 62, 60)
    $gx.FillEllipse((Br '#2e7d32'), ($b - 45), ($g0 - 48), 96, 50)
    for ($k = 0; $k -lt 12; $k++) {
        $gx.FillEllipse((Br '#4caf50'), ($b - 48 + $k * 8), ($g0 - 26 - (($k * 17) % 44)), 6, 6)
    }
}
function Draw-Lying($gx) {
    $x = $ST.PX; $top = $GND - 32
    $gx.FillRectangle((Br '#1f3a5f'), ($x + 30), ($top - 14), 42, 12)
    $gx.FillRectangle((Br '#f8f9fa'), ($x + 68), ($top - 15), 10, 12)
    $gx.FillRectangle((Br '#2b2d42'), ($x - 44), ($top - 20), 78, 19)
    $gx.FillEllipse((Br '#2b2d42'), ($x - 66), ($top - 30), 26, 26)
    $gx.FillEllipse((Br '#f1c27d'), ($x - 60), ($top - 26), 16, 18)
    $gx.FillRectangle((Br '#000000'), ($x - 62), ($top - 20), 16, 5)
    $gx.DrawLine((Pn '#2b2d42' 6), ($x - 28), ($top - 16), ($x - 48), ($top - 8))
    $gx.DrawLine((Pn '#f5f5f5' 3), ($x - 50), ($top - 9), ($x - 38), ($top - 20))
    $gx.FillEllipse((Br '#ff5a1f'), ($x - 41), ($top - 23), 6, 6)
    if ($ST.PunchT -gt 0) {
        $fx = $x + $ST.Face * 62
        $gx.DrawLine((Pn '#2b2d42' 6), $x, ($top - 22), $fx, ($top - 40))
        $gx.FillEllipse((Br '#f1c27d'), ($fx - 6), ($top - 46), 12, 12)
    }
}
function Draw-Fallen($gx) {                              # le joueur vole du banc puis reste étalé au sol, étourdi
    $x = $ST.PX; $f = -$ST.Face                           # $f = sens de la chute (tête de ce côté)
    $p = Clamp (1.0 - $ST.FallT / $PL_FALL_TIME) 0 1
    $q = [math]::Min(1.0, $p * 4.0)
    $y = $GND - ((1.0 - $q) * 32 + [math]::Sin($q * [math]::PI) * 26)
    $lx = if ($f -gt 0) { $x - 62 } else { $x + 28 }      # jambes du côté opposé à la tête
    $sx = if ($f -gt 0) { $x - 70 } else { $x + 61 }
    $hx = $x + $f * 46
    $gx.FillRectangle((Br '#1f3a5f'), $lx, ($y - 14), 34, 12)
    $gx.FillRectangle((Br '#f8f9fa'), $sx, ($y - 15), 9, 13)
    $gx.FillRectangle((Br '#2b2d42'), ($x - 30), ($y - 18), 60, 18)
    $gx.FillEllipse((Br '#2b2d42'), ($hx - 13), ($y - 28), 26, 26)
    $gx.FillEllipse((Br '#f1c27d'), ($hx - 8), ($y - 24), 16, 18)
    $gx.FillRectangle((Br '#000000'), ($hx - 8), ($y - 19), 16, 5)
    if ($q -ge 1.0) {                                     # étoiles autour de la tête
        for ($k = 0; $k -lt 3; $k++) {
            $a = $ST.Time * 6 + $k * 2.1
            $gx.FillEllipse((Br '#ffd23f'), ($hx + [math]::Cos($a) * 18 - 3), ($y - 38 + [math]::Sin($a) * 5 - 3), 6, 6)
        }
    }
}
function Draw-Player($gx) {
    switch ($ST.PState) {
        'Bench' { Draw-Lying $gx }
        'Fallen' { Draw-Fallen $gx }
        'Hidden' {
            $ex = $BUSHX - 6
            $gx.FillEllipse((Br '#ffffff'), ($ex - 9), ($GND - 46), 9, 9)
            $gx.FillEllipse((Br '#ffffff'), ($ex + 4), ($GND - 46), 9, 9)
            $gx.FillEllipse((Br '#000000'), ($ex - 5), ($GND - 43), 4, 4)
            $gx.FillEllipse((Br '#000000'), ($ex + 8), ($GND - 43), 4, 4)
            $gx.FillEllipse((Br '#ff5a1f'), ($ex + 16), ($GND - 34), 5, 5)
        }
        'Stand' {
            $x = $ST.PX; $f = $ST.Face
            Draw-Person $gx $x $GND '#2b2d42' $f $ST.Ph $ST.Moving 'hood' '#f1c27d' '#1f3a5f'
            $gx.FillRectangle((Br '#000000'), ($x + $f * 3 - 6), ($GND - 70), 12, 4)
            $gx.DrawLine((Pn '#f5f5f5' 3), ($x + $f * 7), ($GND - 62), ($x + $f * 17), ($GND - 66))
            $gx.FillEllipse((Br '#ff5a1f'), ($x + $f * 17 - 3), ($GND - 69), 6, 6)
            if ($ST.PunchT -gt 0) {
                $fx = $x + $f * 40
                $gx.DrawLine((Pn '#2b2d42' 7), $x, ($GND - 46), $fx, ($GND - 46))
                $gx.FillEllipse((Br '#f1c27d'), ($fx - 6), ($GND - 52), 12, 12)
            }
        }
    }
}
# tache de fiente sur la tête du joueur (quelques secondes après l'impact)
function Draw-PoopStain($gx) {
    if ($ST.PoopT -le 0 -or $ST.PState -in 'Hidden', 'Fallen') { return }
    if ($ST.PState -eq 'Bench') { $sx = $ST.PX - 62; $sy = $GND - 62 } else { $sx = $ST.PX - 7; $sy = $GND - 83 }
    $gx.FillEllipse((Br '#f5f5f5'), $sx, $sy, 15, 8)
    $gx.FillEllipse((Br '#dcdcdc'), ($sx + 4), ($sy + 5), 7, 6)
    $gx.FillRectangle((Br '#f5f5f5'), ($sx + 10), ($sy + 5), 3, (6 + [math]::Sin($ST.Time * 3) * 2))
}
function Draw-PlayerFull($gx) { Draw-Player $gx; Draw-PoopStain $gx }
function Draw-Dog($gx, $x, $py, $dir, $ph, $moving, $sniff, $pee, $ck, $col) {
    $bob = 0.0; $sw = 0.0
    if ($moving) { $bob = [math]::Abs([math]::Sin($ph * 2)) * 3; $sw = [math]::Sin($ph * 2) * 5 }
    $hd = 0.0; if ($sniff) { $hd = 11 + [math]::Sin($ck * 9) * 2 }          # tête baissée pour renifler
    $leg = '#7f5539'
    $gx.DrawLine((Pn $leg 3), ($x - $dir * 15), ($py - 12 - $bob), ($x - $dir * 15 + $sw), $py)
    $gx.DrawLine((Pn $leg 3), ($x + $dir * 15), ($py - 12 - $bob), ($x + $dir * 15 - $sw), $py)
    $gx.DrawLine((Pn $leg 3), ($x + $dir * 9), ($py - 12 - $bob), ($x + $dir * 9 + $sw), $py)
    if (-not $pee) { $gx.DrawLine((Pn $leg 3), ($x - $dir * 8), ($py - 12 - $bob), ($x - $dir * 8 - $sw), $py) }
    $gx.FillEllipse((Br $col), ($x - 22), ($py - 28 - $bob), 44, 18)                                  # corps
    $gx.DrawLine((Pn $leg 3), ($x - $dir * 21), ($py - 22 - $bob), ($x - $dir * 31), ($py - 34 - $bob + [math]::Sin($ck * 14) * 4))   # queue
    if ($pee) {                                                                                         # patte arrière levée + filet
        $gx.DrawLine((Pn $leg 3), ($x - $dir * 10), ($py - 14), ($x - $dir * 24), ($py - 26))
        for ($k = 1; $k -le 3; $k++) { $gx.FillEllipse((Br '#ffe066'), ($x + $dir * (6 + $k * 7) - 2), ($py - 20 + $k * $k * 1.6), 4, 4) }
    }
    $gx.FillEllipse((Br $col), ($x + $dir * 22 - 8), ($py - 34 - $bob + $hd), 16, 14)                 # tête
    $gx.FillEllipse((Br '#6f4e37'), ($x + $dir * 16 - 3), ($py - 37 - $bob + $hd), 6, 9)              # oreille
    $gx.FillEllipse((Br '#000000'), ($x + $dir * 28 - 2), ($py - 30 - $bob + $hd), 4, 4)              # truffe
    $gx.FillEllipse((Br '#000000'), ($x + $dir * 23), ($py - 31 - $bob + $hd), 2, 2)                  # oeil
}
function Test-InFront($i) { return ($i.State -eq 'Squat' -and ($i.Act -in 'sit', 'sitback', 'perch', 'deliver', 'boules')) }
# personnage assis : $hy = hauteur de l'assise, $fy = sol sous ses pieds
function Draw-Seated($gx, $x, $hy, $fy, $col, $dir, $hat, $skin, $pants) {
    $gx.DrawLine((Pn $pants 7), $x, ($hy - 3), ($x + $dir * 16), ($hy - 3))
    $gx.DrawLine((Pn $pants 7), ($x + $dir * 16), ($hy - 3), ($x + $dir * 16), $fy)
    $gx.FillRectangle((Br $col), ($x - 9), ($hy - 34), 18, 32)
    $gx.FillEllipse((Br $skin), ($x - 9), ($hy - 56), 18, 20)
    Draw-Headgear $gx $x ($hy + 20) $col $dir $hat
}
function Draw-Intruder($gx, $i) {
    $ty = $INTRUDER_TYPES[$i.T]
    $act = $i.Act
    $squat = ($i.State -eq 'Squat')
    $moving = ($i.State -eq 'Walk' -or $i.State -eq 'Flee')
    if ($i.State -eq 'Flee') { $dir = $i.FleeDir }
    elseif ($i.State -eq 'Walk' -or $i.State -eq 'Fly') { $dir = $i.Dir }
    elseif ($squat -and ($act -eq 'ride' -or $act -eq 'pace')) { $dir = $i.Face; $moving = $true }
    else { $dir = Dir-To $i.X $ST.PX }
    $x = $i.X; $py = $GND
    $bubY = $py - 90

    if ($i.Alt -gt 0 -and $ST.Mode -ne 'Play') { return }       # pas de pigeon figé en l'air hors partie
    if ($ty.Acc -eq 'pigeon') {
        if ($i.Alt -gt 0) {                                     # ombre au sol ; pendant la visée, marqueur d'impact clignotant
            $gx.FillEllipse((Br '#000000' 70), ($x - 16), ($GND - 4), 32, 8)
            if ($i.State -eq 'Fly' -and $i.Phase -eq 'Aim') {
                $mk = if (([math]::Floor($ST.Time * 10) % 2) -eq 0) { '#ff1744' } else { '#ffea00' }
                $gx.DrawEllipse((Pn $mk 3), ($x - $PIGEON_HIT_DIST), ($GND - 9), (2 * $PIGEON_HIT_DIST), 16)
            }
        }
        $base = $py; if ($squat) { $base = $GND - 66 }          # perché sur le dossier du banc
        if ($i.Alt -gt 0) { $base = $py - $i.Alt }              # en vol (bombardier)
        $bob = 0
        if ($moving) { $bob = [math]::Abs([math]::Sin($i.Ph * 2)) * 3 }
        elseif ($squat) { $bob = [math]::Max(0, [math]::Sin($i.Ck * 3)) * 4 }
        $gx.DrawLine((Pn '#ff8fab' 2), ($x - 4), ($base - 8), ($x - 4), $base)
        $gx.DrawLine((Pn '#ff8fab' 2), ($x + 5), ($base - 8), ($x + 5), $base)
        $gx.FillEllipse((Br '#9aa0a6'), ($x - 18), ($base - 28 - $bob), 36, 24)
        if ($i.Alt -gt 0) {                                     # ailes qui battent
            $fl = [math]::Abs([math]::Sin($i.Ck * 16)) * 14
            $gx.FillEllipse((Br '#868c93'), ($x - $dir * 4 - 9), ($base - 30 - $bob - $fl), 18, (12 + $fl))
        }
        $gx.FillEllipse((Br '#6d7278'), ($x - 18 - $dir * 4), ($base - 24 - $bob), 20, 14)
        $gx.FillEllipse((Br '#adb5bd'), ($x + $dir * 14 - 7), ($base - 36 - $bob), 14, 14)
        $gx.FillRectangle((Br '#ffb703'), ($x + $dir * 21 - 2), ($base - 30 - $bob), 6, 3)
        $gx.FillEllipse((Br '#000000'), ($x + $dir * 15), ($base - 32 - $bob), 3, 3)
        $bubY = $base - 52
    }
    elseif ($ty.Acc -eq 'dog') {                                  # le chien errant : renifle le banc, puis lève la patte
        $ddir = if ($squat) { Dir-To $i.X $BENCHX } else { $dir }
        $peeing = ($squat -and $i.Flash -gt 0)
        Draw-Dog $gx $x $py $ddir $i.Ph $moving ($squat -and -not $peeing) $peeing $i.Ck $ty.C
        $bubY = $py - 54
    }
    elseif ($squat -and $act -eq 'sit') {                         # Mamie Josette s'assoit et tricote
        Draw-Seated $gx $x ($GND - 32) $GND $ty.C $dir $ty.Hat '#f1c27d' '#34344a'
        $gx.FillEllipse((Br '#ff6b9d'), ($x + $dir * 8 - 6), ($GND - 46), 12, 12)
        $gx.DrawLine((Pn '#dddddd' 2), ($x + $dir * 4), ($GND - 50), ($x + $dir * 22), ($GND - 64))
        $gx.FillRectangle((Br '#8d99ae'), ($x - $dir * 34 - 9), ($GND - 36), 18, 26)
        $gx.FillEllipse((Br '#222222'), ($x - $dir * 34 - 4), ($GND - 10), 8, 8)
        $bubY = $GND - 32 - 60
    }
    elseif ($squat -and $act -eq 'boules') {                      # papi Marcel s'assoit et astique ses boules
        Draw-Seated $gx $x ($GND - 32) $GND $ty.C $dir $ty.Hat '#f1c27d' '#34344a'
        $sh = [math]::Max(0.0, [math]::Sin($i.Ck * 6))
        $gx.FillEllipse((Br '#9aa0a6'), ($x + $dir * 12 - 5), ($GND - 50 - $sh * 3), 10, 10)
        $gx.FillEllipse((Br '#6d7278'), ($x + $dir * 2 - 5), ($GND - 48), 10, 10)
        $gx.FillEllipse((Br '#ffffff' 200), ($x + $dir * 12 - 2), ($GND - 49 - $sh * 3), 3, 3)
        $bubY = $GND - 32 - 60
    }
    elseif ($squat -and $act -eq 'sitback') {                     # le cousin de Dylan, assis sur le dossier, sur son téléphone
        Draw-Seated $gx $x ($GND - 66) ($GND - 32) $ty.C $dir $ty.Hat '#f1c27d' '#34344a'
        $gx.FillRectangle((Br '#7ee8fa'), ($x + $dir * 10 - 3), ($GND - 66 - 28), 6, 10)
        $bubY = $GND - 66 - 60
    }
    else {
        Draw-Person $gx $x $py $ty.C $dir $i.Ph $moving $ty.Hat '#f1c27d' '#34344a'
        switch ($ty.Acc) {
            'scooter' {
                $gx.DrawLine((Pn '#333333' 3), ($x - 20), ($py - 5), ($x + 22), ($py - 5))
                $gx.DrawLine((Pn '#333333' 3), ($x + $dir * 20), ($py - 5), ($x + $dir * 16), ($py - 48))
                $gx.FillEllipse((Br '#111111'), ($x - 22), ($py - 8), 8, 8); $gx.FillEllipse((Br '#111111'), ($x + 16), ($py - 8), 8, 8)
            }
            'caddie' {
                $gx.FillRectangle((Br '#8d99ae'), ($x + $dir * 14 - 9), ($py - 36), 18, 26)
                $gx.FillEllipse((Br '#222222'), ($x + $dir * 14 - 4), ($py - 10), 8, 8)
            }
            'camera' { $gx.FillRectangle((Br '#111111'), ($x + $dir * 8 - 4), ($py - 46), 9, 6) }
            'phone'  { $gx.FillRectangle((Br '#7ee8fa'), ($x + $dir * 9 - 3), ($py - 46), 6, 10) }
            'clip'   { $gx.FillRectangle((Br '#ffffff'), ($x + $dir * 8 - 5), ($py - 48), 10, 13) }
            'earbuds' {
                $gx.FillEllipse((Br '#ffffff'), ($x - $dir - 2), ($py - 67), 4, 4)
                $gx.DrawLine((Pn '#ffffff' 1), ($x - $dir), ($py - 63), ($x - $dir * 3), ($py - 48))
            }
            'perche' {                                                  # perche à selfie + téléphone
                $gx.DrawLine((Pn '#333333' 2), ($x + $dir * 8), ($py - 46), ($x + $dir * 34), ($py - 92))
                $gx.FillRectangle((Br '#7ee8fa'), ($x + $dir * 34 - 3), ($py - 100), 6, 10)
            }
            'speaker' {                                                 # enceinte Bluetooth : le haut-parleur pulse sur le temps
                $bt = 0.0; if ($squat) { $bt = [math]::Max(0.0, [math]::Cos(($i.Ck / $ACT_RAP_BEAT) * 2 * [math]::PI)) }
                $sx = $x - $dir * 30; $rw = 5 + $bt * 3
                $gx.FillRectangle((Br '#222222'), ($sx - 11), ($py - 30), 22, 30)
                $gx.FillEllipse((Br '#ff4fd8'), ($sx - $rw), ($py - 10 - $rw), (2 * $rw), (2 * $rw))
                $gx.FillEllipse((Br '#8d99ae'), ($sx - 3), ($py - 26), 6, 6)
            }
            'boules' { $gx.FillEllipse((Br '#9aa0a6'), ($x + $dir * 9 - 4), ($py - 38), 8, 8) }
            'box'    { if (-not ($squat -and $act -eq 'deliver')) { $gx.FillRectangle((Br '#c68642'), ($x + $dir * 7 - 8), ($py - 56), 16, 14) } }
        }
        if ($squat -and $act -eq 'stretch') {                     # le joggeur s'étire : un bras passe au-dessus de la tête, de gauche à droite
            $sg = [math]::Sin($i.Ck * $ACT_STRETCH_SPEED * 2)
            $gx.DrawLine((Pn $ty.C 5), $x, ($py - 50), ($x + 16 * $sg), ($py - 84 + [math]::Abs($sg) * 6))
        }
        if ($squat -and $act -eq 'rap') {                         # le rappeur tape du pied en rythme
            $tp = [math]::Max(0.0, [math]::Sin(($i.Ck / $ACT_RAP_BEAT) * 2 * [math]::PI))
            $gx.FillRectangle((Br '#ffffff'), ($x + $dir * 4 - 4), ($py - 4 - $tp * 7), 11, 5)
        }
        if ($squat -and $act -eq 'selfie' -and $i.Flash -gt 0) {  # flash du selfie
            $gx.FillEllipse((Br '#ffffff' 210), ($x + $dir * 34 - 20), ($py - 112), 40, 40)
        }
        if ($squat -and $act -eq 'photo' -and $i.Flash -gt 0) {   # flash de l'appareil photo
            $gx.FillEllipse((Br '#ffffff' 210), ($x + $dir * 12 - 22), ($py - 68), 44, 44)
        }
        if ($squat -and $act -eq 'deliver') {                      # le livreur a posé son colis sur le banc
            $side = if ($i.TargetX -ge $BENCHX) { 1 } else { -1 }
            $bxp = $BENCHX + $side * 45
            $gx.FillRectangle((Br '#c68642'), ($bxp - 12), ($GND - 50), 24, 18)
            $gx.FillRectangle((Br '#e9c46a'), ($bxp - 2), ($GND - 50), 4, 18)
        }
    }
    if ($i.UntouchT -gt 0) {                                   # intouchable (défi gagné) : bulle dorée qui pulse + compte à rebours
        $top = $bubY - 4
        $pulse = Quantize-Alpha (130 + 90 * [math]::Sin($ST.Time * 12))
        $gx.FillEllipse((Br '#ffe066' 40), ($x - 26), $top, 52, ($py + 4 - $top))
        $gx.DrawEllipse((Pn '#ffe066' 2 $pulse), ($x - 26), $top, 52, ($py + 4 - $top))
        Draw-Text $gx ('INTOUCHABLE {0:0}' -f [math]::Ceiling($i.UntouchT)) $fXs (Br '#ffe066' 230) ($x - 60) ($GND + 18) 120 14
    }
    if ($i.PunchT -gt 0) {                                     # coup de poing vers le joueur qu'il vient d'éjecter
        $pd = $i.PunchDir
        $gx.DrawLine((Pn '#f1c27d' 7), $x, ($bubY + 44), ($x + $pd * 42), ($bubY + 44))
        $gx.FillEllipse((Br '#f1c27d'), ($x + $pd * 42 - 6), ($bubY + 38), 12, 12)
    }
    Draw-NameTag $gx $x $ty.N '#ffffff' 200
    Draw-ActorBubble $gx $i $bubY
}
function Draw-Dealer($gx, $d) {
    $moving = ($d.State -ne 'Wait')
    $dir = if ($d.State -eq 'Leave') { $d.FleeDir } elseif ($d.State -eq 'Walk') { $d.Dir } else { Dir-To $d.X $ST.PX }
    $x = $d.X; $py = $GND
    Draw-Person $gx $x $py '#2b2d42' $dir $d.Ph $moving 'hood' '#c68642' '#14151f'
    if (-not $d.Dealt) {                                   # manteau ouvert : rangées de pétards
        for ($k = 0; $k -lt 4; $k++) {
            $gx.FillRectangle((Br '#d62828'), ($x + $dir * 3 - 4), ($py - 50 + $k * 7), 8, 4)
            $gx.FillRectangle((Br '#ffd23f'), ($x + $dir * 3 + 4), ($py - 49 + $k * 7), 2, 2)
        }
    }
    $gx.FillEllipse((Br '#1a1a1a'), ($x + $dir * 3 - 6), ($py - 69), 14, 5)       # lunettes noires
    Draw-NameTag $gx $x 'Dealer louche' '#ffd23f' 220
    Draw-ActorBubble $gx $d ($py - 95)
}
function Draw-Mom($gx, $m) {
    $dir = if ($m.State -eq 'Leave') { $m.FleeDir } else { $m.Dir }
    $x = $m.X; $py = $GND
    $dress = '#b5d8f2'; $dressSh = '#8fbfe0'; $blond = '#f6d365'; $skinM = '#fbd7b5'      # jeune, blonde, habillée en bleu clair pastel
    Draw-Person $gx $x $py $dress $dir $m.Ph $true 'none' $skinM $skinM
    $gx.FillRectangle((Br $dress), ($x - 12), ($py - 34), 24, 13)                     # jupe de la robe qui s'évase
    $gx.FillEllipse((Br $dress), ($x + $dir * 3 - 8), ($py - 52), 17, 15)             # silhouette généreuse (poitrine, dessin cartoon)
    $gx.DrawArc((Pn $dressSh 2), ($x + $dir * 3 - 8), ($py - 52), 17, 15, $(if ($dir -gt 0) { -80 } else { 100 }), 160)
    $gx.FillEllipse((Br $blond), ($x - $dir * 13 - 4), ($py - 76), 9, 26)             # longs cheveux blonds dans le dos
    $gx.FillEllipse((Br $blond), ($x - 11), ($py - 81), 22, 12)                       # dessus de la tête
    $gx.FillEllipse((Br $blond), ($x - $dir * 9 - 3), ($py - 75), 7, 10)              # mèche sur le côté
    $gx.FillEllipse((Br '#000000'), ($x + $dir * 3 - 1), ($py - 68), 3, 3)            # œil (redessiné par-dessus les cheveux)
    $gx.FillEllipse((Br '#e58a8a'), ($x + $dir * 4 - 2), ($py - 63), 4, 2)            # petite bouche rose
    $sx = $x + $dir * 36                                                          # poussette devant elle
    $gx.DrawLine((Pn '#444444' 3), ($x + $dir * 8), ($py - 40), ($sx - $dir * 14), ($py - 42))
    $gx.FillRectangle((Br '#457b9d'), ($sx - 16), ($py - 44), 32, 18)
    $hx = if ($dir -gt 0) { $sx - 16 } else { $sx - 4 }
    $gx.FillEllipse((Br '#1d3557'), $hx, ($py - 58), 20, 22)                      # capote
    $gx.FillEllipse((Br '#f1c27d'), ($sx + $dir * 6 - 5), ($py - 52), 10, 10)     # bébé
    if ($m.Angry) {                                                               # le bébé pleure : bouche ouverte et larmes
        $gx.FillEllipse((Br '#b23a48'), ($sx + $dir * 6 - 2), ($py - 46), 4, 3)
        $gx.FillEllipse((Br '#4cc9f0'), ($sx + $dir * 6 - 6), ($py - 49), 2, 3)
        $gx.FillEllipse((Br '#4cc9f0'), ($sx + $dir * 6 + 4), ($py - 49), 2, 3)
    }
    if ($m.State -eq 'Slap') {                                                    # le bras part vers le joueur
        $gx.DrawLine((Pn $skinM 7), $x, ($py - 46), ($x + $dir * 42), ($py - 46))
        $gx.FillEllipse((Br $skinM), ($x + $dir * 42 - 6), ($py - 52), 12, 12)
    }
    $gx.FillEllipse((Br '#111111'), ($sx - 14), ($py - 12), 11, 11)
    $gx.FillEllipse((Br '#111111'), ($sx + 4), ($py - 12), 11, 11)
    Draw-NameTag $gx $x 'Maman poussette' '#ffd6e0' 220
    Draw-ActorBubble $gx $m ($py - 95)
}
function Draw-Dad($gx, $m) {
    $dir = if ($m.State -eq 'Leave') { $m.FleeDir } else { $m.Dir }
    $x = $m.X; $py = $GND
    $shirt = '#6d597a'
    Draw-Person $gx $x $py $shirt $dir $m.Ph $true 'cap' '#e0ac69' '#355070'
    $gx.FillEllipse((Br $shirt), ($x - 22), ($py - 58), 44, 36)                       # gros bide (monsieur balèze)
    $gx.FillEllipse((Br '#5a4a68'), ($x + $dir * 4 - 9), ($py - 46), 18, 14)          # ombre du ventre
    $gx.FillRectangle((Br '#3b2f2f'), ($x - 6 + $dir * 2), ($py - 62), 14, 7)         # barbe
    $gx.FillEllipse((Br '#1a1a1a'), ($x + $dir * 3 - 6), ($py - 71), 14, 5)           # lunettes noires
    $gx.DrawArc((Pn '#ffd23f' 2), ($x - 9), ($py - 58), 18, 14, 0, 180)               # grosse chaîne en or
    $sx = $x + $dir * 46                                                              # poussette devant lui
    $gx.DrawLine((Pn '#444444' 3), ($x + $dir * 16), ($py - 40), ($sx - $dir * 16), ($py - 42))
    for ($k = 0; $k -lt 3; $k++) {                                                    # trois AK-47 qui dépassent
        $bx = $sx + $dir * (-9 + $k * 9); $by = $py - 42
        $tx = $bx + $dir * (12 + $k * 5); $ty = $py - 72 - $k * 5
        $mx = $bx + ($tx - $bx) * 0.45; $my = $by + ($ty - $by) * 0.45
        $gx.DrawLine((Pn '#1b1b1b' 3), $bx, $by, $tx, $ty)                            # canon
        $gx.DrawLine((Pn '#5a3a1e' 5), $bx, $by, $mx, $my)                            # crosse / garde-main
        $gx.DrawLine((Pn '#111111' 3), $mx, $my, ($mx - $dir * 4), ($my + 9))         # chargeur
    }
    $gx.FillRectangle((Br '#2b2b2b'), ($sx - 19), ($py - 44), 38, 18)                 # caisse de la poussette
    $hx = if ($dir -gt 0) { $sx - 19 } else { $sx - 1 }
    $gx.FillEllipse((Br '#111111'), $hx, ($py - 54), 20, 16)                          # capote
    $gx.FillEllipse((Br '#111111'), ($sx - 16), ($py - 12), 11, 11)
    $gx.FillEllipse((Br '#111111'), ($sx + 5), ($py - 12), 11, 11)
    Draw-NameTag $gx $x 'Walking Dad' '#e0c3fc' 220
    Draw-ActorBubble $gx $m ($py - 95)
}
function Draw-Gerard($gx, $g) {
    $moving = ($g.State -ne 'Wait')
    $dir = if ($g.State -eq 'Leave') { $g.FleeDir } elseif ($g.State -eq 'Walk') { $g.Dir } else { Dir-To $g.X $ST.PX }
    $x = $g.X; $py = $GND
    Draw-Person $gx $x $py '#f4a261' $dir $g.Ph $moving 'cap' '#f1c27d' '#1d3557'
    if (-not $g.Done) {                                                           # le colis, tant qu'il n'est pas remis
        $gx.FillRectangle((Br '#c68642'), ($x + $dir * 8 - 12), ($py - 58), 24, 20)
        $gx.FillRectangle((Br '#e9c46a'), ($x + $dir * 8 - 2), ($py - 58), 4, 20)
    }
    if ($g.State -eq 'Wait' -and ([math]::Floor($ST.Time * 3) % 2) -eq 0) { Draw-Text $gx '!' $fMd (Br '#ffea00') ($x - 20) ($py - 140) 40 24 }
    Draw-NameTag $gx $x 'Hé ! J''ai un colis !' '#ffd23f' 220
    Draw-ActorBubble $gx $g ($py - 95)
}
function Draw-Momo($gx, $m) {
    $x = $m.X
    if ($m.State -eq 'Sit') {                                                     # assis sur le banc, il fume son pét'
        $dir = Dir-To $x $BENCHX
        Draw-Seated $gx $x ($GND - 32) $GND '#2d6a4f' $dir 'beanie' '#c68642' '#1b4332'
        $gx.DrawLine((Pn '#f5f5f5' 3), ($x + $dir * 8), ($GND - 72), ($x + $dir * 19), ($GND - 76))
        $gx.FillEllipse((Br '#ff5a1f'), ($x + $dir * 19 - 3), ($GND - 79), 6, 6)
        $by = $GND - 32 - 60
    } else {
        $dir = if ($m.State -eq 'Leave') { $m.FleeDir } else { $m.Dir }
        Draw-Person $gx $x $GND '#2d6a4f' $dir $m.Ph $true 'beanie' '#c68642' '#1b4332'
        $gx.DrawLine((Pn '#f5f5f5' 3), ($x + $dir * 7), ($GND - 62), ($x + $dir * 17), ($GND - 66))
        $gx.FillEllipse((Br '#ff5a1f'), ($x + $dir * 17 - 3), ($GND - 69), 6, 6)
        $by = $GND - 90
    }
    Draw-NameTag $gx $x 'Poto Momo' '#b7e4c7' 220
    Draw-ActorBubble $gx $m $by
}
function Draw-Scooter($gx, $sc) {
    $x = $sc.X; $dr = $sc.Dir
    $gx.FillEllipse((Br '#999999' 130), ($x - $dr * 62), ($GND - 24), 22, 12)                   # fumée du pot d'échappement
    $gx.FillEllipse((Br '#bbbbbb' 90), ($x - $dr * 84), ($GND - 30), 16, 9)
    $gx.FillEllipse((Br '#111111'), ($x - 32), ($GND - 18), 18, 18)
    $gx.FillEllipse((Br '#111111'), ($x + 14), ($GND - 18), 18, 18)
    $gx.FillRectangle((Br '#e63946'), ($x - 30), ($GND - 30), 60, 11)
    $gx.DrawLine((Pn '#333333' 3), ($x + $dr * 22), ($GND - 28), ($x + $dr * 26), ($GND - 62))
    $gx.FillRectangle((Br '#fff3b0'), ($x + $dr * 26 - 3), ($GND - 66), 8, 5)
    Draw-Person $gx ($x - $dr * 10) ($GND - 20) '#ffbe0b' $dr $sc.Ph $false 'hood' '#f1c27d' '#1d3557'
    Draw-Person $gx ($x + $dr * 8) ($GND - 20) '#3a86ff' $dr $sc.Ph $false 'cap' '#c68642' '#1d3557'
}
function Draw-GangDealer($gx, $x, $py, $dir, $ph, $moving) {
    Draw-Person $gx $x $py '#344e41' $dir $ph $moving 'hood' '#c68642' '#14151f'
    $gx.FillEllipse((Br '#1a1a1a'), ($x + $dir * 3 - 6), ($py - 69), 14, 5)                          # lunettes noires
    $gx.FillRectangle((Br '#d62828'), ($x - 9), ($py - 62), 18, 3)                                    # bandana
    $gx.DrawLine((Pn '#5a3a1e' 5), ($x - $dir * 8), ($py - 36), ($x + $dir * 6), ($py - 38))         # AK-47 : crosse + garde-main
    $gx.DrawLine((Pn '#1b1b1b' 4), ($x + $dir * 6), ($py - 38), ($x + $dir * 26), ($py - 40))        # corps
    $gx.DrawLine((Pn '#1b1b1b' 2), ($x + $dir * 26), ($py - 40), ($x + $dir * 40), ($py - 41))       # canon
    $gx.DrawLine((Pn '#111111' 4), ($x + $dir * 14), ($py - 38), ($x + $dir * 10), ($py - 26))       # chargeur courbe
}
# assaillant de la séquence de défaite : keuf, dealer armé ou intrus
function Draw-Attacker($gx, $a, $dir, $ph) {
    switch ($a.Kind) {
        'Cop'    { Draw-Cop $gx $a.X $GND $dir $ph $true }
        'Dealer' { Draw-GangDealer $gx $a.X $GND $dir $ph $true }
        default  {
            $ty = $INTRUDER_TYPES[$a.T]
            if ($ty.Acc -eq 'pigeon') {
                $bob = [math]::Abs([math]::Sin($ph * 2)) * 6; $x = $a.X; $base = $GND - 8
                $gx.FillEllipse((Br '#9aa0a6'), ($x - 18), ($base - 28 - $bob), 36, 24)
                $gx.FillEllipse((Br '#adb5bd'), ($x + $dir * 14 - 7), ($base - 36 - $bob), 14, 14)
                $gx.FillRectangle((Br '#ffb703'), ($x + $dir * 21 - 2), ($base - 30 - $bob), 6, 3)
            } elseif ($ty.Acc -eq 'dog') { Draw-Dog $gx $a.X $GND $dir $ph $true $false $false $ph $ty.C
            } else { Draw-Person $gx $a.X $GND $ty.C $dir $ph $true $ty.Hat '#f1c27d' '#34344a' }
        }
    }
}
# le dealer qui prend la place du joueur sur le banc (fin de partie)
function Draw-BenchDealer($gx) {
    $x = $BENCHX; $hy = $GND - 32
    Draw-Seated $gx $x $hy $GND '#2b2d42' 1 'none' '#c68642' '#14151f'
    $gx.FillEllipse((Br '#2b2d42'), ($x - 11), ($hy - 61), 22, 16)                                    # capuche
    $gx.FillEllipse((Br '#c68642'), ($x - 6), ($hy - 55), 13, 14)
    $gx.FillEllipse((Br '#1a1a1a'), ($x + 1), ($hy - 51), 9, 4)                                       # lunettes noires
    for ($k = 0; $k -lt 3; $k++) { $gx.FillRectangle((Br '#d62828'), ($x + 4 + $k * 7), ($hy - 12), 5, 9) }   # pétards sur les genoux
    Draw-NameTag $gx $x 'Dealer louche' '#ffd23f' 220
}
function Draw-Hud($gx) {
    $gx.FillRectangle((Br '#000000' 150), 10, 10, 312, 58)
    $gx.DrawString('RÉPUTATION', $fSm, (Br '#ffffff'), [single]18, [single]12)
    $gx.FillRectangle((Br '#2a2a2a'), 18, 38, 280, 18)
    $r = [math]::Max(0, $ST.Rep)
    $col = '#4caf50'; if ($r -lt 60) { $col = '#ffc107' }; if ($r -lt 30) { $col = '#e53935' }
    if ($r -lt 25 -and ([math]::Floor($ST.Time * 6) % 2) -eq 0) { $col = '#ff1744' }
    $gx.FillRectangle((Br $col), 18, 38, (280 * $r / 100), 18)
    $boostOn = ($ST.RepBoostT -gt 0)
    $gx.DrawRectangle((Pn $(if ($boostOn) { '#00e5ff' } else { '#ffffff' }) 2), 18, 38, 280, 18)
    if ($boostOn) { $gx.DrawString(('BOOST ×{0:0.#}  {1:0.0} s' -f $REP_BOOST_MULT, $ST.RepBoostT), $fSm, (Br '#00e5ff'), [single]118, [single]12) }
    $gx.DrawString(('{0:N0}%' -f $r), $fSm, (Br '#ffffff'), [single]262, [single]12)

    $mins = [int][math]::Floor($ST.Elapsed / 60); $secs = [int]($ST.Elapsed % 60)
    $gx.FillRectangle((Br '#000000' 150), ($SCW - 240), 10, 230, 90)
    $gx.DrawString(('RESPECT  {0:N0}' -f $ST.Score), $fMd, (Br '#ffd23f'), [single]($SCW - 230), [single]12)
    $gx.DrawString(('TEMPS  {0}:{1:00}      RECORD  {2}' -f $mins, $secs, $ST.Best), $fSm, (Br '#ffffff'), [single]($SCW - 230), [single]40)
    $gx.DrawString(('DIFFICULTÉ  {0:N0} %' -f (Get-Difficulty)), $fXs, (Br '#ff9f1c'), [single]($SCW - 230), [single]62)
    $nsq = Get-SquatCount
    $csq = if ($nsq -ge ($SQUAT_LOSE_COUNT - 1)) { '#ff5252' } else { '#ffffff' }
    $gx.DrawString(('INTRUS AU BANC  {0} / {1}' -f $nsq, $SQUAT_LOSE_COUNT), $fXs, (Br $csq), [single]($SCW - 230), [single]79)

    if ($ST.WinOn) { Draw-WinHold $gx }
    if ($ST.ReliefOn) { Draw-Relief $gx }

    $gx.FillRectangle((Br '#000000' 150), 0, ($SCH - 44), $SCW, 44)
    $gx.DrawString('[←/→] bouger   [ENTRÉE] banc / buisson   [ESPACE] frapper   [ÉCHAP] pause', $fXs, (Br '#dddddd'), [single]10, [single]($SCH - 40))
    $gx.DrawString((Music-Label), $fXs, (Br '#8ecae6'), [single]10, [single]($SCH - 22))
    if ($ST.Err) { $gx.DrawString($ST.Err, $fXs, (Br '#ff5252'), [single]420, [single]($SCH - 22)) }
}
# indicateur de victoire (haut, au centre) : rappelle la condition et décompte les secondes
function Draw-WinHold($gx) {
    $bw = 300; $bh = 78
    $bx = ($SCW - $bw) / 2; $by = 10
    $flash = ([math]::Floor($ST.Time * 4) % 2) -eq 0
    $gx.FillRectangle((Br '#000000' 170), $bx, $by, $bw, $bh)
    $gx.DrawRectangle((Pn $(if ($flash) { '#ffd23f' } else { '#ffffff' }) 3), $bx, $by, $bw, $bh)
    Draw-Text $gx ('MAINTIENS {0:0} % DE RÉPUTATION' -f $WIN_REP) $fSm (Br '#ffffff') $bx ($by + 4) $bw 22
    Draw-Text $gx ('{0} s' -f [int][math]::Ceiling([math]::Max(0.0, $ST.WinT))) $fLg (Br '#ffd23f') $bx ($by + 24) $bw 44
    $frac = [math]::Max(0.0, [math]::Min(1.0, $ST.WinT / [math]::Max(0.1, [double]$WIN_HOLD_TIME)))
    $gx.FillRectangle((Br '#2a2a2a'), ($bx + 10), ($by + $bh - 9), ($bw - 20), 5)
    $gx.FillRectangle((Br '#7CFC00'), ($bx + 10), ($by + $bh - 9), (($bw - 20) * $frac), 5)
}
# indicateur de relève (haut, au centre ; sous le décompte de réputation s'il est aussi actif)
function Draw-Relief($gx) {
    $bw = 300; $bh = 56
    $bx = ($SCW - $bw) / 2; $by = $(if ($ST.WinOn) { 94 } else { 10 })
    $left = [math]::Max(0.0, $WIN_TIME_LIMIT - $ST.Elapsed)
    $flash = ([math]::Floor($ST.Time * 4) % 2) -eq 0
    $held = [bool]$ST.ReliefHeld
    $accent = if ($held) { '#ff9f1c' } else { '#7ee8fa' }
    $gx.FillRectangle((Br '#000000' 170), $bx, $by, $bw, $bh)
    $gx.DrawRectangle((Pn $(if ($flash) { $accent } else { '#ffffff' }) 3), $bx, $by, $bw, $bh)
    Draw-Text $gx $(if ($held) { 'RELÈVE REPORTÉE : PATROUILLE !' } else { 'UN FRERO VA FAIRE LA RELÈVE' }) $fSm (Br '#ffffff') $bx ($by + 4) $bw 22
    Draw-Text $gx ('{0} s{1}' -f [int][math]::Ceiling($left), $(if ($held) { '  (en pause)' } else { '' })) $fMd (Br $accent) $bx ($by + 26) $bw 26
}
function Draw-Duel($gx) {
    $d = $ST.Duel
    if ($null -eq $d) { return }
    $px0 = ($SCW - 520) / 2; $py0 = 105
    $gx.FillRectangle((Br '#0d0d1a' 230), $px0, $py0, 520, 215)
    $gx.DrawRectangle((Pn '#ffd166' 3), $px0, $py0, 520, 215)
    $info = $DUEL_INFO[$d.Kind]
    Draw-Text $gx $info[0] $fMd (Br '#ffd166') $px0 ($py0 + 8) 520 28
    Draw-Text $gx $info[1] $fSm (Br '#ffffff') $px0 ($py0 + 36) 520 22
    switch ($d.Kind) {
        { $_ -in 'pfc', 'puits' } {
            $line = '[1] Pierre     [2] Feuille     [3] Ciseaux'
            if ($d.Kind -eq 'puits') { $line += '     [4] Puits' }
            Draw-Text $gx $line $fMd (Br '#ffffff') $px0 ($py0 + 80) 520 30
            Draw-Text $gx 'Adversaire : ???' $fSm (Br '#aaaaaa') $px0 ($py0 + 112) 520 22
            if ($d.Msg) { Draw-Text $gx $d.Msg $fMd (Br '#7ee8fa') $px0 ($py0 + 138) 520 26 }
        }
        'reflex' { Draw-Text $gx $d.Key $fXl (Br '#ffffff') $px0 ($py0 + 62) 520 90 }
        'rap' {
            $hx = $px0 + 90; $ly = $py0 + 88
            $gx.FillRectangle((Br '#1b1b2f'), ($px0 + 20), ($ly - 24), 480, 48)
            $gx.DrawEllipse((Pn '#ffd166' 3), ($hx - 22), ($ly - 22), 44, 44)                   # cercle de validation
            $el = $d.Max - $d.T
            foreach ($nt in $d.Notes) {
                $nx = $hx + ($nt.At - $el) * $DUEL_RAP_SPEED
                if ($nt.State -ne 'Hit' -and $nx -gt ($px0 + 26) -and $nx -lt ($px0 + 494)) {
                    $nc = if ($nt.State -eq 'Miss') { '#ff5252' } else { '#7ee8fa' }
                    $gx.FillEllipse((Br $nc), ($nx - 17), ($ly - 17), 34, 34)
                    Draw-Text $gx $nt.Key $fMd (Br '#000000') ($nx - 17) ($ly - 17) 34 34
                }
            }
            Draw-Text $gx ('Flow : {0} / {1}   (il en faut {2})   touches : {3}' -f $d.Hits, $DUEL_RAP_NOTES, $DUEL_RAP_NEED, ($DUEL_RAP_KEYS -join ' ')) $fSm (Br '#ffffff') $px0 ($py0 + 114) 520 20
        }
        'spam' {
            $gx.FillRectangle((Br '#2a2a2a'), ($px0 + 40), ($py0 + 90), 440, 28)
            $gx.FillRectangle((Br '#ff9f1c'), ($px0 + 40), ($py0 + 90), (440 * [math]::Min(1, $d.Count / $d.Need)), 28)
            $gx.DrawRectangle((Pn '#ffffff' 2), ($px0 + 40), ($py0 + 90), 440, 28)
            Draw-Text $gx ('{0} / {1}' -f $d.Count, $d.Need) $fMd (Br '#ffffff') $px0 ($py0 + 124) 520 24
        }
    }
    if ($null -ne $d.Result) {
        if ($d.Result -eq 'win') { Draw-Text $gx 'GAGNÉ !' $fLg (Br '#7CFC00') $px0 ($py0 + 160) 520 40 }
        elseif ($d.Result -eq 'refuse') { Draw-Text $gx 'DÉGONFLÉ !' $fLg (Br '#ff9f1c') $px0 ($py0 + 160) 520 40 }
        else { Draw-Text $gx 'PERDU !' $fLg (Br '#ff5252') $px0 ($py0 + 160) 520 40 }
        if ($d.Kind -notin 'pfc', 'puits') { Draw-Text $gx $d.Msg $fSm (Br '#ffffff') $px0 ($py0 + 134) 520 22 }
    } else {
        Draw-Text $gx '[X] refuser le défi  (p''tite fiote)' $fXs (Br '#aaaaaa') $px0 ($py0 + 170) 520 18
        $gx.FillRectangle((Br '#2a2a2a'), ($px0 + 20), ($py0 + 192), 480, 10)
        $gx.FillRectangle((Br '#ff5252'), ($px0 + 20), ($py0 + 192), (480 * [math]::Max(0, $d.T / $d.Max)), 10)
    }
}
function Draw-Overlays($gx) {
    $P = $ST.Patrol
    if ($P.State -eq 'Warn' -or $P.State -eq 'Pass') {
        $flip = ([math]::Floor($ST.Time * 4) % 2) -eq 0
        $sc = if ($P.Kind -eq 'Dealer') { if ($flip) { '#ff6d00' } else { '#00c853' } } else { if ($flip) { '#ff0000' } else { '#0050ff' } }
        $gx.FillRectangle((Br $sc 45), 0, 0, $SCW, $SCH)
    }
    if ($P.State -eq 'Warn') {
        if ($P.Kind -eq 'Dealer') {
            if (([math]::Floor($ST.Time * 3) % 2) -eq 0) { Draw-Text $gx '!!! DEALERS ARMÉS EN APPROCHE !!!' $fLg (Br '#ffa000') 0 100 $SCW 50 }
            Draw-Text $gx ('TAC-TAC-TAC... (AK-47)   ' + [math]::Ceiling($P.T)) $fMd (Br '#ffffff') 0 150 $SCW 30
        } else {
            if (([math]::Floor($ST.Time * 3) % 2) -eq 0) { Draw-Text $gx '!!! KEUFS EN APPROCHE !!!' $fLg (Br '#ff5252') 0 100 $SCW 50 }
            Draw-Text $gx ('WIIOU... WIIOU...   ' + [math]::Ceiling($P.T)) $fMd (Br '#ffffff') 0 150 $SCW 30
        }
        if ($ST.PState -ne 'Hidden') {
            $gx.FillPolygon((Br '#ffea00'), $BUSH_ARROW)
            Draw-Text $gx 'PLANQUE-TOI ICI' $fMd (Br '#ffea00') ($BUSHX - 100) ($GND - 160) 200 24
        }
    }
    if ($ST.BannerT -gt 0 -and $ST.Banner -and $P.State -ne 'Warn') {
        Draw-Text $gx $ST.Banner $fMd (Br '#000000') 1 111 $SCW 30
        Draw-Text $gx $ST.Banner $fMd (Br '#ffffff') 0 110 $SCW 30
    }
    $scw0 = $ST.Scooter                                                       # avertissement : des scooters arrivent par ce côté
    if ($ST.Mode -eq 'Play' -and $null -ne $scw0 -and $scw0.State -eq 'Warn' -and ([math]::Floor($ST.Time * 6) % 2) -eq 0) {
        $ax = if ($scw0.FromLeft) { 10 } else { $SCW - 310 }
        $at = if ($scw0.FromLeft) { '>>> BRRRR >>>' } else { '<<< BRRRR <<<' }
        Draw-Text $gx $at $fLg (Br '#ffa000') $ax ($GND - 150) 300 40
    }
    # indications contextuelles
    if ($ST.Mode -eq 'Play' -and $null -eq $ST.Duel) {
        $gr = Gerard-Ready
        if ($gr -and $ST.PState -in 'Bench', 'Stand') { Draw-Bubble $gx $ST.Gerard.X ($GND - 135) '[ENTRÉE] Réceptionner le colis' }
        if ($ST.PState -eq 'Stand') {
            if (-not $gr -and [math]::Abs($ST.PX - $BENCHX) -lt $PL_BENCH_REACH) { Draw-Bubble $gx $BENCHX ($GND - 75) '[ENTRÉE] S''allonger' }
            if ([math]::Abs($ST.PX - $BUSHX) -lt $PL_BUSH_REACH) { Draw-Bubble $gx $BUSHX ($GND - 95) '[ENTRÉE] Se planquer' }
        }
        if ($ST.PState -eq 'Hidden') {
            $t = if ($P.State -eq 'Pass') { 'Chuuut... (sortir = repéré)' } else { '[ENTRÉE] ou [←][→] Sortir' }
            Draw-Bubble $gx $BUSHX ($GND - 95) $t
        }
    }
}
# ---- Image complète : décor -> personnages -> effets -> interface / écrans
# fond composé, circulation, avant-plan (trottoir, banc...), buisson ; $ox, $oy = secousse d'écran
function Draw-World($gx, $ox, $oy) {
    if ($AMB.Dirty) { Render-Backdrop }                  # ciel, immeubles, fenêtres : recomposé seulement quand quelque chose a changé
    $gx.DrawImage($bg, 0, 0, [int]$WINW, [int]$WINH)     # fond composé, 1:1 en pixels réels
    $gx.ScaleTransform([single]$VS, [single]$VS)         # tout le reste en coordonnées logiques
    Draw-WindowFades $gx                                 # fenêtres en train de s'allumer / s'éteindre
    Draw-Cars $gx                                        # circulation : devant les immeubles, derrière trottoir et personnages
    $gx.ResetTransform()
    $gx.TranslateTransform([single]$ox, [single]$oy)
    $gx.DrawImage($script:FrontBmp, $script:FrontDest, 0, $script:FrontY0, [int]$WINW, ([int]$WINH - $script:FrontY0), [System.Drawing.GraphicsUnit]::Pixel)     # trottoir, lampadaire, poubelle, banc
    $gx.ScaleTransform([single]$VS, [single]$VS)
    Draw-Bush $gx
}
# intrus, personnages occasionnels, joueur (de l'arrière vers l'avant) ; masqués pendant la baston hors-champ et à l'écran de game over
function Draw-Actors($gx) {
    $D = $ST.Dead
    if ($ST.Mode -eq 'Over' -or ($ST.Mode -eq 'Dead' -and $D.Phase -ge 2)) { return }
    foreach ($i in $ST.Intr) { if (-not (Test-InFront $i)) { Draw-Intruder $gx $i } }
    if ($null -ne $ST.Dealer) { Draw-Dealer $gx $ST.Dealer }
    if ($null -ne $ST.Gerard) { Draw-Gerard $gx $ST.Gerard }
    Draw-PlayerFull $gx
    foreach ($i in $ST.Intr) { if (Test-InFront $i) { Draw-Intruder $gx $i } }     # assis / perchés : devant le joueur
    if ($null -ne $ST.Mom) { Draw-Mom $gx $ST.Mom }                                 # la maman passe devant le joueur (et sa bulle reste au premier plan)
    if ($null -ne $ST.Dad) { Draw-Dad $gx $ST.Dad }
    if ($null -ne $ST.Momo) { Draw-Momo $gx $ST.Momo }
    if ($ST.Mode -eq 'Play' -and $null -ne $ST.Scooter -and $ST.Scooter.State -eq 'Pass') { Draw-Scooter $gx $ST.Scooter }
}
# la patrouille (deux keufs ou deux dealers armés) qui traverse l'écran
function Draw-Patrol($gx) {
    $P = $ST.Patrol
    if ($ST.Mode -ne 'Play' -or $P.State -ne 'Pass') { return }
    if ($P.Kind -eq 'Dealer') {
        Draw-GangDealer $gx $P.X $GND 1 ($ST.Time * 5) $true
        Draw-GangDealer $gx ($P.X - $COP_GAP) $GND 1 ($ST.Time * 5 + 1) $true
    } else {
        Draw-Cop $gx $P.X $GND 1 ($ST.Time * 5) $true
        Draw-Cop $gx ($P.X - $COP_GAP) $GND 1 ($ST.Time * 5 + 1) $true
    }
    if ($P.Bub -and $P.X -ge ($SCW * $PATROL_SAY_FROM) -and $P.X -le ($SCW * $PATROL_SAY_TO)) { Draw-Bubble $gx $P.X ($GND - 100) $P.Bub }      # une seule bulle, au-dessus du meneur, du 1er au 2e tiers de l'écran
}
# séquence de défaite : assaillants qui foncent sur le joueur puis l'emmènent ; le dealer qui prend sa place sur le banc
function Draw-DefeatSequence($gx) {
    if ($ST.Mode -ne 'Dead') { return }
    $D = $ST.Dead
    if ($D.Phase -lt 2) {
        foreach ($a in $D.A) {
            $dr = if ($D.Phase -eq 0) { Dir-To $a.X (Get-AttackerTarget $a) } else { $D.DragDir }
            Draw-Attacker $gx $a $dr ($ST.Time * 9 + $a.Row * 2 + $a.Side)
        }
        if ($D.Phase -eq 1) { Draw-Bubble $gx $ST.PX ($GND - 100) 'ATTENDEZ, JE PEUX EXPLIQUER !' }
    }
    if ($ST.BenchDealer) { Draw-BenchDealer $gx }
}
# fientes de pigeon en chute (+ marqueur d'impact au sol)
function Draw-Drops($gx) {
    if ($ST.Mode -ne 'Play') { return }
    foreach ($d in $ST.Drops) {
        $u = [math]::Min(1.0, $d.T / $d.Dur)
        $gx.DrawEllipse((Pn '#ff1744' 2), ($d.X - 14), ($GND - 7), 28, 10)
        $yy = $GND - $d.Alt0 * (1.0 - $u * $u)
        $gx.FillEllipse((Br '#f5f5f5'), ($d.X - 4), ($yy - 10), 8, 11)
        $gx.DrawEllipse((Pn '#9aa0a6' 1), ($d.X - 4), ($yy - 10), 8, 11)
    }
}
function Draw-Smoke($gx) {
    foreach ($p in $ST.Smoke) {
        $a = [int][math]::Max(0, [math]::Min(255, $SMOKE_ALPHA * $p.life / $SMOKE_LIFE))
        $gx.FillEllipse((Br '#d9d9d9' $a), ($p.x - $p.r), ($p.y - $p.r), (2 * $p.r), (2 * $p.r))
    }
}
function Draw-Fx($gx) {                              # effets texte (« PAF ! », « RESPECT +... »), ombre noire puis texte coloré
    foreach ($f in $ST.Fx) {
        Draw-Text $gx $f.Txt $fLg (Br '#000000') ($f.X - 149) ($f.Y - 19) 300 40
        Draw-Text $gx $f.Txt $fLg (Br $f.Col) ($f.X - 150) ($f.Y - 20) 300 40
    }
}
# interface et écrans par-dessus le jeu (sans secousse d'écran)
function Draw-MenuScreen($gx) {
    $gx.FillRectangle((Br '#000000' 165), 0, 0, $SCW, $SCH)
    Draw-Text $gx 'KAÏRA SIMULATOR,' $fXl (Br '#ffd23f') 0 40 $SCW 80
    Draw-Text $gx 'BÂTARD' $fXl (Br '#ff4fd8') 0 105 $SCW 80
    $help = @(
        'Reste allongé sur le banc en fumant ton pét'' : ta réputation explose !',
        'Te lever fait chuter ta réput'', yo. Mais si un mec s''pointe montre-lui c''qui l''patron !',
        ' ',
        'Keufs OU dealers rivaux en approche : planque-toi dans l''buisson mec !',
        'La street c''est la vie dure, crois-moi mon gars fais attention.',
        ' ',
        'Viré ou repéré = tu t''fais marave !',
        ('VICTOIRE : {0:0} % de réputation tenus {1:0} s d''affilée, ou tiens {2:0} minutes (un frero prend la relève) !' -f $WIN_REP, $WIN_HOLD_TIME, ($WIN_TIME_LIMIT / 60)),
        '[←/→] bouger   [ENTRÉE] banc / buisson   [ESPACE] frapper   [ÉCHAP] pause'
    )
    $yy = 192
    foreach ($h in $help) { Draw-Text $gx $h $fSm (Br '#ffffff') 0 $yy $SCW 24; $yy += 26 }
    if (([math]::Floor($ST.Time * 2) % 2) -eq 0) { Draw-Text $gx 'ENTRÉE pour commencer' $fLg (Br '#7CFC00') 0 434 $SCW 50 }
    Draw-Text $gx 'C''est le jeu de la vie, la vraie... Gros batard !' $fXs (Br '#aaaaaa') 0 ($SCH - 60) $SCW 16
    $gx.DrawString((Music-Label), $fXs, (Br '#8ecae6'), [single]10, [single]($SCH - 22))
}
function Draw-WinScreen($gx) {
    $gx.FillRectangle((Br '#000000' 170), 0, 0, $SCW, $SCH)
    Draw-Text $gx 'VICTOIRE, BÂTARD !' $fXl (Br '#ffd23f') 0 70 $SCW 90
    if ($ST.WinKind -eq 'time') {
        Draw-Text $gx ('{0:0} minutes tenues sur le banc.' -f ($WIN_TIME_LIMIT / 60)) $fMd (Br '#ffffff') 0 190 $SCW 30
        Draw-Text $gx 'Un frero a pris la relève. Tu peux enfin souffler.' $fSm (Br '#cccccc') 0 225 $SCW 26
    } else {
        Draw-Text $gx ('{0:0} % de réputation tenus pendant {1:0} secondes.' -f $WIN_REP, $WIN_HOLD_TIME) $fMd (Br '#ffffff') 0 190 $SCW 30
        Draw-Text $gx 'Le banc est à toi. Le quartier te respecte.' $fSm (Br '#cccccc') 0 225 $SCW 26
    }
    Draw-Text $gx ('RESPECT : {0:N0}      RECORD : {1}' -f $ST.Score, $ST.Best) $fLg (Br '#ffd23f') 0 258 $SCW 50
    if (([math]::Floor($ST.Time * 2) % 2) -eq 0) { Draw-Text $gx 'ENTRÉE pour rejouer' $fLg (Br '#7CFC00') 0 308 $SCW 50 }
}
function Draw-GameOverScreen($gx) {
    $D = $ST.Dead
    $gx.FillRectangle((Br '#000000' 190), 0, 0, $SCW, $SCH)
    Draw-Text $gx 'T''AS PRIS CHER, BÂTARD.' $fXl (Br '#ff5252') 0 70 $SCW 90
    $why = switch ($D.Cause) {
        'spotted' { if ($D.Who -eq 'Dealer') { 'Repéré par les dealers armés : t''étais pas assez planqué.' } else { 'Repéré par les keufs : t''étais pas assez planqué.' } }
        'squat'   { 'Le banc est squatté de partout : les intrus ont pris le dessus.' }
        default   { 'Réputation à zéro : les dealers récupèrent leur territoire.' }
    }
    $sub = switch ($D.Who) {
        'Cop'    { 'Les keufs en ont profité pour te mettre une marave. Hors-champ, par pudeur.' }
        'Intr'   { 'Les intrus t''ont mis une marave collective. Hors-champ, par pudeur.' }
        default  { if ($D.Cause -eq 'spotted') { 'Les dealers t''ont réglé ça à la crosse d''AK. Hors-champ, par pudeur.' } else { 'Les dealers t''ont mis une marave. Hors-champ, par pudeur.' } }
    }
    Draw-Text $gx $why $fMd (Br '#ffffff') 0 190 $SCW 30
    Draw-Text $gx $sub $fSm (Br '#cccccc') 0 225 $SCW 26
    Draw-Text $gx ('RESPECT : {0:N0}      RECORD : {1}' -f $ST.Score, $ST.Best) $fLg (Br '#ffd23f') 0 258 $SCW 50
    if (([math]::Floor($ST.Time * 2) % 2) -eq 0) { Draw-Text $gx 'ENTRÉE pour rejouer' $fLg (Br '#7CFC00') 0 308 $SCW 50 }
    if ($ST.BenchDealer) { Draw-BenchDealer $gx }          # un dealer a pris ta place sur le banc
}
function Draw-Interface($gx) {
    $mode = $ST.Mode
    if ($mode -eq 'Play' -or $mode -eq 'Dead') { Draw-Overlays $gx; Draw-Hud $gx }
    if ($mode -eq 'Play') { Draw-Duel $gx }
    if ($mode -eq 'Dead' -and $ST.Dead.Phase -eq 2) {
        $gx.FillRectangle((Br '#000000' 110), 0, 0, $SCW, $SCH)
        Draw-Text $gx '*bruits de baston hors-champ*' $fIt (Br '#ffffff') 0 ($SCH / 2 - 20) $SCW 40
    }
    if ($mode -eq 'Play' -and $ST.Paused) {
        $gx.FillRectangle((Br '#000000' 150), 0, 0, $SCW, $SCH)
        Draw-Text $gx 'PAUSE' $fXl (Br '#ffffff') 0 220 $SCW 90
    }
    switch ($mode) {
        'Menu' { Draw-MenuScreen $gx }
        'Win'  { Draw-WinScreen $gx }
        'Over' { Draw-GameOverScreen $gx }
    }
}
function Draw-Scene($gx) {
    $gx.SmoothingMode = 'AntiAlias'
    $gx.TextRenderingHint = 'AntiAlias'
    $gx.ResetTransform()
    $ox = 0; $oy = 0
    if ($ST.Shake -gt 0) { $ox = $Rnd.Next(-4, 5) * $VS; $oy = $Rnd.Next(-4, 5) * $VS }
    $gx.TranslateTransform([single]$ox, [single]$oy)
    Draw-World $gx $ox $oy
    Draw-Actors $gx
    Draw-Patrol $gx
    Draw-DefeatSequence $gx
    Draw-Drops $gx
    Draw-Smoke $gx
    Draw-Fx $gx
    $gx.ResetTransform()
    $gx.ScaleTransform([single]$VS, [single]$VS)
    Draw-Interface $gx
}

# ==========================================================================
#  FENÊTRE ET BOUCLE  -  formulaire, clavier, timer
# ==========================================================================
function Start-Game {
    Reset-Game
    $ST.Mode = 'Play'
    $ST.Err = ''
    Stop-AllSfx
}
function On-Key($k) {
    if ($k -in $KEY.Quit -and $ST.Mode -ne 'Play') { $form.Close(); return }      # en partie, Échap ouvre / ferme la pause
    switch ($ST.Mode) {
        'Menu' { if ($k -in $KEY.StartGame) { Start-Game; Play-Sfx 'GameIntro' } }       # l'intro ne se joue que depuis le menu
        'Over' { if ($k -in $KEY.Restart) { Start-Game } }
        'Win'  { if ($k -in $KEY.Restart -and ($ST.Time - $ST.WinAt) -gt 1.5) { Start-Game } }      # court délai : évite de relancer sans le vouloir en martelant ENTRÉE
        'Play' {
            if ($k -in $KEY.Pause) { Set-Paused (-not $ST.Paused); return }
            if ($ST.Paused) { return }
            if ($null -ne $ST.Duel) { Duel-Key $k; return }
            if ($k -in $KEY.Interact) { Interact }
            elseif ($k -in $KEY.Punch) { Punch }
        }
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Kaïra Simulator, bâtard'
$form.AutoScaleMode = 'None'                 # pas de mise à l'échelle automatique WinForms
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.ClientSize = New-Object System.Drawing.Size($WIN_MIN_WIDTH, [int]($WIN_MIN_WIDTH / 16 * 10))

# Fenêtre = $WIN_SCREEN_RATIO de l'écran (bordures comprises), zone de jeu toujours en 16:10 exact
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$ncW = $form.Width - $form.ClientSize.Width
$ncH = $form.Height - $form.ClientSize.Height
$availW = $scr.Width * $WIN_SCREEN_RATIO - $ncW
$availH = $scr.Height * $WIN_SCREEN_RATIO - $ncH
$WINW = [int]([math]::Floor([math]::Min($availW, $availH * 1.6) / 16) * 16)   # multiple de 16 => ratio exact
$WINW = [math]::Max($WIN_MIN_WIDTH, $WINW)
$WINH = [int]($WINW / 16 * 10)
$VS = $WINW / $SCW
$form.ClientSize = New-Object System.Drawing.Size($WINW, $WINH)
$bg = Build-Background
$form.KeyPreview = $true
$form.BackColor = [System.Drawing.Color]::Black
$form.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic').SetValue($form, $true, $null)

$form.Add_Paint({
    param($sender, $ev)
    try { Draw-Scene $ev.Graphics } catch { $ST.Err = 'Dessin : ' + $_.Exception.Message }
})
$form.Add_KeyDown({
    param($sender, $ev)
    $k = $ev.KeyCode.ToString()
    $first = -not $ST.Held[$k]
    $ST.Held[$k] = $true
    $ev.Handled = $true; $ev.SuppressKeyPress = $true
    if ($first) { try { On-Key $k } catch { $ST.Err = 'Touche : ' + $_.Exception.Message } }
})
$form.Add_KeyUp({
    param($sender, $ev)
    $ST.Held[$ev.KeyCode.ToString()] = $false
})
$form.Add_Deactivate({ $ST.Held.Clear() })

$clockGame = [Diagnostics.Stopwatch]::StartNew()
$script:LastT = 0.0
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $TICK_MS
$timer.Add_Tick({
    $now = $clockGame.Elapsed.TotalSeconds
    $dt = [math]::Min($MAX_DT, $now - $script:LastT)
    $script:LastT = $now
    try { Update $dt; Update-Music } catch { $ST.Err = 'Jeu : ' + $_.Exception.Message }
    $form.Invalidate()
})
$form.Add_FormClosed({ $timer.Stop(); Close-Audio })

Reset-Game
$timer.Start()
[System.Windows.Forms.Application]::Run($form)
