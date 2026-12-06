# Mindset : thèmes personnalisés (packs) de la suite, repris des packs de Nevermind et Evermind.
#
# Un pack de la suite est un zip (par exemple Thème-Exemple.zip) avec ses images, sa police, et un fichier de réglage
# par appli : pack-mindset.json, puis pack-<id>.json pour chaque appli de apps.json (pack-nevermind.json, pack-evermind.json...),
# au même format que le pack.json de chaque appli. Une appli sans réglage dans le pack reprend les couleurs de celui de
# Mindset (<données>\Mindset\packs\<id>\pack.json), qu'elle lit elle-même.
# Importé dans Mindset (Paramètres, Apparence), il est installé pour chacune, dans son dossier de données :
#   <données de la suite>\Mindset\packs\<id>\     <données>\Nevermind\packs\<id>\     <données>\Evermind\packs\<id>\
# Choisi dans Mindset, il devient le thème de la suite (« pack:<id> » dans suite.json) : les applis gérées le prennent.
# Les packs restent sur le PC et ne passent jamais par GitHub (on peut y mettre ses propres images, pour un usage privé).
#
# pack-mindset.json :
#   Name, Desc        nom et description          Base       thème de couleurs (neon, crepuscule...), ou Colors { P, S, T, NH, NS, Map }
#   Hello             bonjour de l'en-tête (« {0} » = Bonjour ou Bonsoir)
#   Logo              image à la place du M (LogoFrames, LogoDelay : planche animée ; LogoGlow : lueur, il lévite)
#   Mascotte          personnage animé dans l'en-tête { File, Frames, Delay, Flip }
#   Footer            dessin animé en bas de la fenêtre { File, Frames, Delay, Height }
#   TabIcons          icônes des onglets de gauche { accueil, nevermind, evermind, parametres = { File, Frames, Delay } }
#   Background        image de fond sous un voile (BackgroundOpacity 0 à 1, BackgroundAlign « bas-droite »...)
#   Font, FontScope   police : sur les titres (« titres ») ou partout (« tout ») ; FontPixel false : police lisse
#   Console           (facultatif) les images de la nouvelle interface, la console de Mindset et l'accueil de Nevermind :
#                     { Tuiles { pc, perf... = image }, Mascotte, Chargement { File, Effet « tourne » ou « aucun » },
#                       Fond, FondOpacite, Logo }. Sans Fond : Background et BackgroundOpacity. Un pack sans ce bloc reste valable.
#                     Logo : le logo de la nouvelle interface (PNG, WebP, GIF, animé possible), à la place de Logo, qui reste
#                     l'image fixe des fenêtres.
#                     Mindset s'en sert dans sa console (console.ps1) : fond de l'écran en grand, mascotte du menu,
#                     image de chargement à l'ouverture d'une appli, logo, couleurs et police du pack.
# Chargé par Mindset.ps1 avant themes.ps1 (qui choisit le thème) ; les visuels sont posés après la fenêtre.

$PacksDir = Join-Path $DataDir 'packs'
# Le réglage de chaque appli dans un pack : Mindset, puis toutes celles de apps.json (lu à l'import : applis.ps1 est chargé après)
function Get-PackAppliFichiers {
    $f = [ordered]@{ Mindset = 'pack-mindset.json' }
    foreach ($a in $script:Applis) { $f[$a.Nom] = "pack-$($a.Id).json" }
    $f
}

# Un nom de fichier du pack : simple, sans dossier (rien ne peut sortir du dossier du pack)
function Test-NomFichierPack($Nom) { $Nom -is [string] -and $Nom -match '^[\w .()-]{1,80}$' -and $Nom -notmatch '\.\.' }

# Les couleurs d'un réglage de pack (Colors) : P, S et T en « #RRGGBB », les clés et valeurs de Map en « RRGGBB » (le # est
# permis), rien d'autre. Elles sont mises telles quelles dans le texte de la fenêtre : une valeur avec des guillemets ou
# des balises en changerait la description, et une simple faute (« red », « #0F0 ») empêcherait l'appli de s'ouvrir.
function Test-CouleursPack($Colors) {
    if ($null -eq $Colors) { return $true }
    if ($Colors -is [string] -or $Colors -isnot [pscustomobject]) { return $false }
    foreach ($n in 'P', 'S', 'T') {
        $v = $Colors.PSObject.Properties[$n]
        if ($v -and ($v.Value -isnot [string] -or $v.Value -cnotmatch '^#[0-9A-Fa-f]{6}\z')) { return $false }
    }
    $map = $Colors.PSObject.Properties['Map']
    if ($map -and $null -ne $map.Value) {
        if ($map.Value -isnot [pscustomobject]) { return $false }
        foreach ($pr in $map.Value.PSObject.Properties) { if ($pr.Name -cnotmatch '^#?[0-9A-Fa-f]{6}\z' -or $pr.Value -isnot [string] -or $pr.Value -cnotmatch '^#?[0-9A-Fa-f]{6}\z') { return $false } }
    }
    $true
}

function Get-ThemePack([string]$Id) {
    if ($Id -notmatch '^[a-z0-9-]{1,40}$') { return $null }
    $dir = Join-Path $PacksDir $Id
    $f = Join-Path $dir 'pack.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { Write-Log "Pack $Id illisible : $_"; return $null }
    $fichier = { param($n) if ((Test-NomFichierPack $n) -and (Test-Path -LiteralPath (Join-Path $dir ([string]$n)))) { Join-Path $dir ([string]$n) } else { $null } }
    $p = @{ Id = $Id; Dir = $dir; Name = [string]$j.Name; Desc = [string]$j.Desc; Base = [string]$j.Base; Hello = [string]$j.Hello; Font = $null; FontScope = 'titres' }
    if (-not $p.Name) { $p.Name = $Id }
    $p.Logo = & $fichier $j.Logo
    $p.LogoFrames = [math]::Max(1, [int]$j.LogoFrames); $p.LogoDelay = [math]::Max(30, [int]$j.LogoDelay); $p.LogoGlow = [string]$j.LogoGlow
    $p.Mascotte = $null
    if ($j.Mascotte -and (& $fichier $j.Mascotte.File)) { $p.Mascotte = @{ File = (& $fichier $j.Mascotte.File); Frames = [math]::Max(1, [int]$j.Mascotte.Frames); Delay = [math]::Max(40, [int]$j.Mascotte.Delay); Flip = [bool]$j.Mascotte.Flip } }
    $p.Footer = $null
    if ($j.Footer -and (& $fichier $j.Footer.File)) { $p.Footer = @{ File = (& $fichier $j.Footer.File); Frames = [math]::Max(1, [int]$j.Footer.Frames); Delay = [math]::Max(40, [int]$j.Footer.Delay); Height = [math]::Min(48, [math]::Max(16, [int]$j.Footer.Height)) } }
    $p.TabIcons = @{}
    if ($j.TabIcons) {
        foreach ($pr in $j.TabIcons.PSObject.Properties) {
            $v = $pr.Value
            if ($pr.Name -match '^[a-z]+$' -and (& $fichier $v.File)) { $p.TabIcons[$pr.Name] = @{ File = (& $fichier $v.File); Frames = [math]::Max(1, [int]$v.Frames); Delay = [math]::Max(40, [int]$v.Delay); Glow = [string]$v.Glow } }
        }
    }
    $p.Background = & $fichier $j.Background
    $p.BackgroundOpacity = if ($j.BackgroundOpacity) { [math]::Min(1.0, [math]::Max(0.05, [double]$j.BackgroundOpacity)) } else { 0.35 }
    $al = ([string]$j.BackgroundAlign).ToLowerInvariant()
    $p.BackgroundAlignX = if ($al -match 'droite') { 'Right' } elseif ($al -match 'gauche') { 'Left' } else { 'Center' }
    $p.BackgroundAlignY = if ($al -match 'bas') { 'Bottom' } elseif ($al -match 'haut') { 'Top' } else { 'Center' }
    if (& $fichier $j.Font) { $p.Font = & $fichier $j.Font; if ([string]$j.FontScope -eq 'tout') { $p.FontScope = 'tout' } }
    $p.FontPixel = if ($null -ne $j.FontPixel) { [bool]$j.FontPixel } else { $true }
    # Bloc « Console » : seulement des images du dossier du pack, aux extensions attendues (le reste est ignoré)
    $p.Console = $null
    if ($j.Console -and $j.Console -isnot [string]) {
        $c = $j.Console
        $image = { param($n, $ext) $f = & $fichier $n; if ($f -and $f -match "\.($ext)$") { $f } else { $null } }
        $tuiles = @{}
        if ($c.Tuiles) { foreach ($pr in $c.Tuiles.PSObject.Properties) { $f = & $image $pr.Value 'png|webp'; if ($pr.Name -match '^[a-z]{1,20}$' -and $f) { $tuiles[$pr.Name] = $f } } }
        $ch = $null
        $chf = if ($c.Chargement -is [string]) { $c.Chargement } elseif ($c.Chargement) { $c.Chargement.File } else { $null }
        $f = & $image $chf 'png|webp|gif|jpe?g'
        if ($f) { $ch = @{ File = $f; Effet = $(if ($c.Chargement -isnot [string] -and [string]$c.Chargement.Effet -eq 'tourne') { 'tourne' } else { 'aucun' }) } }
        $fond = & $image $c.Fond 'png|webp|gif|jpe?g'
        $op = $null
        if ($fond -and $null -ne $c.FondOpacite) { try { $op = [math]::Min(1.0, [math]::Max(0.05, [double]$c.FondOpacite)) } catch {} }
        if (-not $fond -and $p.Background) { $fond = $p.Background; $op = $p.BackgroundOpacity }
        $p.Console = @{ Tuiles = $tuiles; Mascotte = (& $image $c.Mascotte 'png|webp|gif|jpe?g'); Chargement = $ch; Fond = $fond; FondOpacite = $(if ($null -ne $op) { $op } else { 0.35 })
            Logo = (& $image $c.Logo 'png|webp|gif') }
    }
    # Couleurs propres au pack : un thème « pack-<id> » ajouté à la liste (jamais proposé comme thème de base)
    if ($j.Colors -and -not (Test-CouleursPack $j.Colors)) { Write-Log "Thème $Id : couleurs mal écrites, ignorées (thème de base)" }
    elseif ($j.Colors -and $j.Colors.P -and $j.Colors.S -and $j.Colors.T -and $AppThemes) {
        $map = @{}
        if ($j.Colors.Map) { foreach ($pr in $j.Colors.Map.PSObject.Properties) { $map[$pr.Name.TrimStart('#').ToUpper()] = ([string]$pr.Value).TrimStart('#').ToUpper() } }
        $key = "pack-$Id"
        $AppThemes[$key] = @{ Name = $p.Name; Desc = $p.Desc; P = [string]$j.Colors.P; S = [string]$j.Colors.S; T = [string]$j.Colors.T
            NH = $(if ($null -ne $j.Colors.NH) { [double]$j.Colors.NH } else { $null }); NS = $(if ($j.Colors.NS) { [double]$j.Colors.NS } else { 1.0 })
            Map = $map; Font = $null; Pack = $true }
        $p.Base = $key
    }
    if ($AppThemes -and -not $AppThemes.Contains($p.Base)) { $p.Base = 'neon' }
    $p
}

function Get-ThemePacks {
    if (-not (Test-Path -LiteralPath $PacksDir)) { return @() }
    $aRetirer = @(Get-PacksARetirer)   # (un thème supprimé dont un dossier était encore pris n'est plus proposé)
    @(Get-ChildItem -LiteralPath $PacksDir -Directory | Where-Object { $aRetirer -notcontains $_.Name } | ForEach-Object { Get-ThemePack $_.Name } | Where-Object { $_ })
}

# Le format d'une image d'après ses premiers octets : png, jpeg, gif, webp, ou rien
function Get-FormatImagePack([byte[]]$B) {
    if (-not $B -or $B.Length -lt 12) { return $null }
    if ($B[0] -eq 0x89 -and $B[1] -eq 0x50 -and $B[2] -eq 0x4E -and $B[3] -eq 0x47) { return 'png' }
    if ($B[0] -eq 0xFF -and $B[1] -eq 0xD8 -and $B[2] -eq 0xFF) { return 'jpeg' }
    $t = [Text.Encoding]::ASCII.GetString($B, 0, 12)
    if ($t.StartsWith('GIF8')) { return 'gif' }
    if ($t.StartsWith('RIFF') -and $t.Substring(8, 4) -eq 'WEBP') { return 'webp' }
    $null
}
function Read-DebutEntree($Entree) {
    $s = $Entree.Open()
    try { $b = New-Object byte[] 12; $n = 0; while ($n -lt 12) { $k = $s.Read($b, $n, 12 - $n); if ($k -le 0) { break }; $n += $k }; if ($n -lt 12) { $null } else { , $b } } finally { $s.Dispose() }
}

# ---------------------------------------------------------------------------
# Importer un pack de la suite (zip) : vérifié, puis installé pour Mindset et pour chaque appli qu'il prévoit
# ---------------------------------------------------------------------------
function Import-PackSuite([string]$Zip) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $id = (([IO.Path]::GetFileNameWithoutExtension($Zip) -replace '^(?i)th[eè]me-', '').Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -replace '[^\w\-]', '-').ToLower().Trim('-')
    if ($id -notmatch '^[a-z0-9-]{1,40}$') { throw 'Le nom de ce fichier ne convient pas pour un thème (lettres, chiffres et tirets).' }
    # Un thème déjà installé sous ce nom est remplacé par la nouvelle version (dit ensuite dans la page : « mis à jour »)
    $script:PackRemplace = [bool](Get-ThemePack $id) -and (@(Get-PacksARetirer) -notcontains $id)
    $script:PackEnAttente = @()   # (les applis dont l'ancienne version était prise : la nouvelle attend le prochain démarrage)
    $za = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        $entrees = @($za.Entries | Where-Object { $_.Name })
        if (-not ($entrees | Where-Object { $_.Name -eq 'pack-mindset.json' })) {
            if ($entrees | Where-Object { $_.Name -eq 'pack.json' }) { throw 'Ce zip est un thème pour une seule appli. Un thème de la suite contient pack-mindset.json, puis un réglage par appli (pack-nevermind.json...).' }
            throw 'Ce zip ne contient pas de thème de la suite (pack-mindset.json).'
        }
        $total = ($entrees | Measure-Object Length -Sum).Sum
        if ($total -gt 60MB) { throw 'Ce thème est trop lourd (plus de 60 Mo).' }
        # Seulement des fichiers simples (pas de dossier) aux extensions attendues, chacun d'un poids raisonnable ; une
        # image est vraiment une image (PNG, JPEG, GIF ou WebP, quelle que soit son extension parmi celles-ci)
        foreach ($e in $entrees) {
            if ($e.FullName -ne $e.Name -or -not (Test-NomFichierPack $e.Name) -or $e.Name -notmatch '\.(png|jpe?g|gif|webp|ttf|otf|json)$') { throw "Fichier inattendu dans le thème : $($e.FullName)" }
            $max = if ($e.Name -match '\.json$') { 1MB } elseif ($e.Name -match '\.(ttf|otf)$') { 10MB } else { 15MB }
            if ($e.Length -gt $max) { throw "Ce fichier du thème est trop lourd : $($e.Name) (plus de $($max / 1MB) Mo)." }
            if ($e.Name -match '\.(png|jpe?g|gif|webp)$' -and -not (Get-FormatImagePack (Read-DebutEntree $e))) { throw "Ce fichier du thème n'est pas une image : $($e.Name)" }
        }
        # Chaque réglage (pack-mindset.json, pack-<appli>.json) : ses couleurs bien écrites et sa police un simple nom de
        # fichier du thème, sinon rien n'est importé (ni pour Mindset ni pour les applis, qui les mettent dans leur fenêtre)
        foreach ($e in @($entrees | Where-Object { $_.Name -like 'pack-*.json' })) {
            $s = $e.Open()
            try { $texte = (New-Object IO.StreamReader($s, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $s.Dispose() }
            $r = $null
            try { $r = $texte.TrimStart([char]0xFEFF) | ConvertFrom-Json } catch {}
            if (-not $r) { continue }   # (illisible : pas de thème pour cette appli, ou refusé plus bas pour Mindset)
            $police = $r.PSObject.Properties['Font']
            if (-not (Test-CouleursPack $r.Colors) -or ($police -and $null -ne $police.Value -and -not (Test-NomFichierPack $police.Value))) {
                throw "Ce thème contient une couleur ou une police mal écrite ($($e.Name)) : il n'a pas été importé."
            }
        }
        $installes = @()
        # Réimporté après une suppression pas finie : ce qui restait de l'ancien est retiré d'abord, et il n'est plus à retirer
        if (@(Get-PacksARetirer) -contains $id) { [void](Remove-DossiersPack $id); Set-PacksARetirer @(Get-PacksARetirer | Where-Object { $_ -ne $id }) }
        $fichiers = Get-PackAppliFichiers
        foreach ($appli in $fichiers.Keys) {
            $reglage = $entrees | Where-Object { $_.Name -eq $fichiers[$appli] } | Select-Object -First 1
            if (-not $reglage) { continue }
            $dest = if ($appli -eq 'Mindset') { Join-Path $PacksDir $id } else { Join-Path $SuiteDir "$appli\packs\$id" }
            $tmp = "$dest.nouveau"
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
            New-Item -ItemType Directory -Force -Path $tmp | Out-Null
            foreach ($e in $entrees) {
                if ($e.Name -like 'pack-*.json') { continue }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $tmp $e.Name), $true)
            }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($reglage, (Join-Path $tmp 'pack.json'), $true)
            # L'ancienne version est échangée d'un bloc, jamais supprimée fichier par fichier : si une appli ouverte tient
            # un de ses fichiers (une police), elle reste entière, et la nouvelle attend le prochain démarrage de Mindset
            $attente = Join-Path $PacksEnAttenteDir "$appli\$id"
            if (Test-Path -LiteralPath $attente) { Remove-Item -LiteralPath $attente -Recurse -Force }
            if (Set-DossierPack $tmp $dest) { $installes += $appli }
            else {
                New-Item -ItemType Directory -Force -Path (Split-Path $attente -Parent) | Out-Null
                [IO.Directory]::Move($tmp, $attente)
                $script:PackEnAttente += $appli
            }
        }
    } finally { $za.Dispose() }
    if (-not (Get-ThemePack $id)) { throw 'Le réglage de ce thème pour Mindset (pack-mindset.json) est illisible.' }
    Write-Log "Thème de la suite $(if ($script:PackRemplace) { 'mis à jour' } else { 'importé' }) : $id ($($installes -join ', '))$(if ($script:PackEnAttente.Count) { " ; nouvelle version mise en place au prochain démarrage de Mindset pour $($script:PackEnAttente -join ', ') (thème utilisé)" })"
    $id
}

# Une version d'un thème qui n'a pas pu remplacer l'ancienne (prise par une appli ouverte) attend ici le prochain démarrage
# de Mindset : <données>\Mindset\packs-en-attente\<Appli>\<id>. Les anciennes versions échangées passent par
# packs-anciens avant d'être supprimées (ce qui reste encore pris y est retiré au démarrage suivant).
$PacksEnAttenteDir = Join-Path $DataDir 'packs-en-attente'
$PacksAnciensDir = Join-Path $DataDir 'packs-anciens'

# Met le dossier $Nouveau à la place de $Dest. L'ancien est d'abord renommé d'un bloc (un fichier ouvert fait échouer le
# renommage sans rien déplacer), puis supprimé. $false si l'ancien est pris : il reste alors entier, et $Nouveau n'a pas bougé.
function Set-DossierPack([string]$Nouveau, [string]$Dest) {
    if (-not (Test-Path -LiteralPath $Dest)) { [IO.Directory]::Move($Nouveau, $Dest); return $true }
    New-Item -ItemType Directory -Force -Path $PacksAnciensDir | Out-Null
    $ancien = Join-Path $PacksAnciensDir ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $ok = $false
    for ($n = 0; $n -lt 3 -and -not $ok; $n++) { try { [IO.Directory]::Move($Dest, $ancien); $ok = $true } catch { Start-Sleep -Milliseconds 200 } }
    if (-not $ok) { return $false }
    try { [IO.Directory]::Move($Nouveau, $Dest) } catch { [IO.Directory]::Move($ancien, $Dest); throw }
    try { [IO.Directory]::Delete($ancien, $true) } catch {}   # (sinon retiré au prochain démarrage)
    $true
}

# Au démarrage : les nouvelles versions de thèmes en attente sont mises en place, et les anciennes versions restées
# prises sont supprimées
function Complete-PacksEnAttente {
    if (Test-Path -LiteralPath $PacksAnciensDir) {
        foreach ($d in @(Get-ChildItem -LiteralPath $PacksAnciensDir -Directory -ErrorAction SilentlyContinue)) { try { [IO.Directory]::Delete($d.FullName, $true) } catch {} }
    }
    if (-not (Test-Path -LiteralPath $PacksEnAttenteDir)) { return }
    $aRetirer = @(Get-PacksARetirer)
    $fichiers = Get-PackAppliFichiers
    foreach ($a in @(Get-ChildItem -LiteralPath $PacksEnAttenteDir -Directory -ErrorAction SilentlyContinue)) {
        foreach ($p in @(Get-ChildItem -LiteralPath $a.FullName -Directory -ErrorAction SilentlyContinue)) {
            $id = $p.Name
            try {
                # (un thème supprimé depuis, ou une appli qui n'est plus dans apps.json : la version en attente est jetée)
                if (-not $fichiers.Contains($a.Name) -or $id -cnotmatch '^[a-z0-9-]{1,40}$' -or $aRetirer -contains $id) { [IO.Directory]::Delete($p.FullName, $true); continue }
                $dest = if ($a.Name -eq 'Mindset') { Join-Path $PacksDir $id } else { Join-Path $SuiteDir "$($a.Name)\packs\$id" }
                if (Set-DossierPack $p.FullName $dest) { Write-Log "Thème $id : nouvelle version mise en place pour $($a.Name)" }
            } catch { Write-Log "Thème $id : nouvelle version pour $($a.Name) pas mise en place ($($_.Exception.Message))" }
        }
    }
}

# ---------------------------------------------------------------------------
# Supprimer un thème de la suite : son dossier là où Import-PackSuite l'a installé (<données>\Mindset\packs\<id> et
# <données>\<Appli>\packs\<id> pour chaque appli de apps.json), et rien d'autre. Un dossier encore pris (une appli
# ouverte qui s'en sert) est noté dans packs-a-retirer.txt : Mindset le retire à son prochain démarrage.
# ---------------------------------------------------------------------------
$FichierPacksARetirer = Join-Path $DataDir 'packs-a-retirer.txt'
function Get-PacksARetirer {
    if (-not (Test-Path -LiteralPath $FichierPacksARetirer)) { return @() }
    try { @([IO.File]::ReadAllLines($FichierPacksARetirer) | ForEach-Object { $_.Trim() } | Where-Object { $_ -cmatch '^[a-z0-9-]{1,40}$' } | Select-Object -Unique) } catch { @() }
}
function Set-PacksARetirer($Ids) {
    $l = @($Ids | Where-Object { $_ -cmatch '^[a-z0-9-]{1,40}$' } | Select-Object -Unique)
    try {
        if ($l.Count) { [IO.File]::WriteAllLines($FichierPacksARetirer, [string[]]$l) }
        elseif (Test-Path -LiteralPath $FichierPacksARetirer) { Remove-Item -LiteralPath $FichierPacksARetirer -Force }
    } catch { Write-Log "Liste des thèmes à retirer : $_" }
}

# Les dossiers d'un pack, chacun vérifié : juste sous le dossier « packs » de Mindset ou d'une appli de apps.json
function Get-DossiersPackSuite([string]$Id) {
    if ($Id -cnotmatch '^[a-z0-9-]{1,40}$') { return @() }
    $fichiers = Get-PackAppliFichiers
    @(foreach ($appli in $fichiers.Keys) {
        $racine = if ($appli -eq 'Mindset') { $PacksDir } else { Join-Path $SuiteDir "$appli\packs" }
        try { $r = [IO.Path]::GetFullPath($racine).TrimEnd([char]92) + [char]92; $d = [IO.Path]::GetFullPath((Join-Path $racine $Id)) } catch { continue }
        if ((Split-Path $racine -Leaf) -eq 'packs' -and $d.StartsWith($r, [StringComparison]::OrdinalIgnoreCase) -and $d.Substring($r.Length) -ceq $Id) { $d }
    })
}

# Retire les dossiers du pack (et un import interrompu, « <id>.nouveau ») : $true si tout est parti
function Remove-DossiersPack([string]$Id) {
    $tout = $true
    foreach ($d in Get-DossiersPackSuite $Id) {
        foreach ($x in $d, "$d.nouveau") {
            if (-not (Test-Path -LiteralPath $x)) { continue }
            try { Remove-Item -LiteralPath $x -Recurse -Force -ErrorAction Stop; Write-Log "Thème $Id retiré : $x" }
            catch { $tout = $false; Write-Log "Thème $Id : $x pas encore retiré ($($_.Exception.Message))" }
        }
    }
    # (et sa nouvelle version en attente du prochain démarrage, s'il y en a une)
    if ($Id -cmatch '^[a-z0-9-]{1,40}$' -and (Test-Path -LiteralPath $PacksEnAttenteDir)) {
        foreach ($a in @(Get-ChildItem -LiteralPath $PacksEnAttenteDir -Directory -ErrorAction SilentlyContinue)) {
            $x = Join-Path $a.FullName $Id
            if (Test-Path -LiteralPath $x) { try { [IO.Directory]::Delete($x, $true) } catch { $tout = $false } }
        }
    }
    $tout
}

function Remove-PackSuite([string]$Id) {
    if ($Id -cnotmatch '^[a-z0-9-]{1,40}$') { return $false }
    $ok = Remove-DossiersPack $Id
    $l = @(Get-PacksARetirer | Where-Object { $_ -ne $Id })
    if (-not $ok) { $l += $Id }
    Set-PacksARetirer $l
    Write-Log "Thème de la suite supprimé : $Id$(if (-not $ok) { ' (des dossiers encore pris, retirés plus tard)' })"
    $ok
}

# Au démarrage (une fois apps.json lu) : les thèmes supprimés dont un dossier était encore pris
function Clear-PacksARetirer {
    Complete-PacksEnAttente
    $l = @(Get-PacksARetirer)
    if (-not $l.Count) { return }
    Set-PacksARetirer @($l | Where-Object { -not (Remove-DossiersPack $_) })
}

# ---------------------------------------------------------------------------
# Visuels d'un pack (après le chargement de la fenêtre) : fond, mascotte, dessin du bas, icônes des onglets
# ---------------------------------------------------------------------------
# Planche PNG (images côte à côte) découpée en images prêtes à afficher
function Get-SheetFrames([string]$File, [int]$Count) {
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.UriSource = New-Object Uri $File; $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze()
    $fw = [int]($bi.PixelWidth / [math]::Max(1, $Count))
    @(for ($i = 0; $i -lt $Count; $i++) { $c = New-Object System.Windows.Media.Imaging.CroppedBitmap $bi, ([System.Windows.Int32Rect]::new($i * $fw, 0, $fw, $bi.PixelHeight)); $c.Freeze(); $c })
}

# Une image qui défile en boucle, seulement fenêtre visible (rien ne tourne quand Mindset est caché)
function Start-Defilement($Img, $Frames, [int]$Delay) {
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds($Delay)
    $t.Tag = @{ Img = $Img; Frames = $Frames; Frame = 0 }
    $t.Add_Tick({ param($s) if (-not $Window.IsVisible -or $Window.WindowState -eq 'Minimized') { return }; $x = $s.Tag; $x.Frame = ($x.Frame + 1) % $x.Frames.Count; $x.Img.Source = $x.Frames[$x.Frame] })
    if ($Frames.Count -gt 1 -and -not $EnTest) { $t.Start() }
    $t
}

# Image fixe : elle sautille en boucle ; lévitation lumineuse si une couleur est donnée
function Start-Sautille($Img, [double]$Haut = 6, [string]$Lueur = '') {
    $mv = New-Object System.Windows.Media.TranslateTransform
    $grp = New-Object System.Windows.Media.TransformGroup
    if ($Img.RenderTransform -is [System.Windows.Media.ScaleTransform]) { $grp.Children.Add($Img.RenderTransform) }
    $grp.Children.Add($mv)
    $Img.RenderTransformOrigin = [System.Windows.Point]::new(0.5, 0.5); $Img.RenderTransform = $grp
    if ($Lueur) {
        $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
        $fx.Color = [System.Windows.Media.ColorConverter]::ConvertFromString($Lueur); $fx.ShadowDepth = 0; $fx.Opacity = 0.9; $fx.BlurRadius = 10
        $Img.Effect = $fx
    }
    if ($EnTest) { return }
    $ease = New-Object System.Windows.Media.Animation.SineEase; $ease.EasingMode = 'EaseInOut'
    $up = New-Object System.Windows.Media.Animation.DoubleAnimation 0, (-$Haut), ([System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($(if ($Lueur) { 900 } else { 320 }))))
    $up.AutoReverse = $true; $up.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever; $up.EasingFunction = $ease
    [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($up, 30)
    Start-BoucleVisible $Img $mv ([System.Windows.Media.TranslateTransform]::YProperty) $up   # (seulement quand on la voit : logo.ps1)
}

# Police pixel partout : tailles « pixel exactes » (8, 12, 16 ou 24), nettes et sans débordement
function Get-PackFontSize([double]$Size) { if ($Size -lt 15) { 8 } elseif ($Size -lt 21) { 12 } elseif ($Size -lt 30) { 16 } else { 24 } }
function Update-TaillesPixel($Racine) {
    $pile = New-Object System.Collections.Stack
    $pile.Push($Racine)
    while ($pile.Count) {
        $el = $pile.Pop()
        if ($el -is [System.Windows.Controls.TextBlock] -or $el -is [System.Windows.Controls.Control]) {
            if ($el.FontSize -notin 8, 12, 16, 24) { $el.FontSize = Get-PackFontSize $el.FontSize }
        }
        if ($el -is [System.Windows.Media.Visual]) {
            $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el)
            for ($i = 0; $i -lt $n; $i++) { $pile.Push([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i)) }
        }
    }
}

function Initialize-PackVisuels {
    if (-not $ThemePack) { return }
    $script:PackTimers = @()
    # Fond : l'image, puis un voile sombre qui garde le texte lisible
    if ($ThemePack.Background) {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.UriSource = New-Object Uri $ThemePack.Background; $bi.DecodePixelWidth = 1920; $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze()
        $brush = New-Object System.Windows.Media.ImageBrush $bi
        $brush.Stretch = 'UniformToFill'; $brush.AlignmentX = $ThemePack.BackgroundAlignX; $brush.AlignmentY = $ThemePack.BackgroundAlignY
        $img = New-Object System.Windows.Shapes.Rectangle; $img.Fill = $brush; $img.Opacity = $ThemePack.BackgroundOpacity
        [void]$ui.BackdropDeco.Children.Add($img)
        $voile = New-Object System.Windows.Shapes.Rectangle
        $vb = New-Object System.Windows.Media.LinearGradientBrush; $vb.StartPoint = [System.Windows.Point]::new(0, 0); $vb.EndPoint = [System.Windows.Point]::new(0, 1)
        foreach ($c in @(@('#99000000', 0), @('#33000000', 0.5), @('#AA000000', 1))) { [void]$vb.GradientStops.Add([System.Windows.Media.GradientStop]::new([System.Windows.Media.ColorConverter]::ConvertFromString($c[0]), $c[1])) }
        $voile.Fill = $vb
        [void]$ui.BackdropDeco.Children.Add($voile)
    }
    # Police pixel partout : les textes créés par le code passent aussi en tailles pixel (vérifié 3 fois par seconde au plus)
    if ($PackFont -and $ThemePack.FontScope -eq 'tout' -and $ThemePack.FontPixel) {
        $script:PixelAFaire = $true
        $Window.Add_LayoutUpdated({ $script:PixelAFaire = $true })
        $script:PixelTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:PixelTimer.Interval = [TimeSpan]::FromMilliseconds(350)
        $script:PixelTimer.Add_Tick({ if ($script:PixelAFaire -and $Window.IsVisible) { $script:PixelAFaire = $false; Update-TaillesPixel $Window } })
        $script:PixelTimer.Start()
        Update-TaillesPixel $Window
    }
    # Mascotte : le personnage du thème, animé dans l'en-tête
    if ($ThemePack.Mascotte) {
        $M = $ThemePack.Mascotte
        $frames = Get-SheetFrames $M.File $M.Frames
        $img = New-Object System.Windows.Controls.Image
        $img.Source = $frames[0]; $img.Height = 64; $img.Stretch = 'Uniform'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, $(if ($frames[0].PixelHeight -le 64) { 'NearestNeighbor' } else { 'HighQuality' }))
        if ($M.Flip) { $img.RenderTransformOrigin = [System.Windows.Point]::new(0.5, 0.5); $img.RenderTransform = New-Object System.Windows.Media.ScaleTransform -1, 1 }
        $ui.Mascotte.Child = $img; $ui.Mascotte.Visibility = 'Visible'
        if ($frames.Count -gt 1) { $script:PackTimers += Start-Defilement $img $frames $M.Delay } else { Start-Sautille $img 8 }
    }
    # Dessin animé en bas de la fenêtre
    if ($ThemePack.Footer) {
        $F = $ThemePack.Footer
        $frames = Get-SheetFrames $F.File $F.Frames
        $img = New-Object System.Windows.Controls.Image
        $img.Source = $frames[0]; $img.Height = $F.Height; $img.Stretch = 'Uniform'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, $(if ($F.Height -ge $frames[0].PixelHeight) { 'NearestNeighbor' } else { 'HighQuality' }))
        $ui.FooterArt.Child = $img; $ui.FooterArt.Visibility = 'Visible'
        $script:PackTimers += Start-Defilement $img $frames $F.Delay
    }
}

# Icône animée d'un onglet de gauche (à la place de sa pastille) : immobile, animée au survol
function New-IconeOnglet([string]$Id) {
    if (-not $ThemePack -or -not $ThemePack.TabIcons.ContainsKey($Id)) { return $null }
    $def = $ThemePack.TabIcons[$Id]
    try { $frames = Get-SheetFrames $def.File $def.Frames } catch { return $null }
    $img = New-Object System.Windows.Controls.Image
    $img.Source = $frames[0]; $img.Height = 22; $img.Width = 22; $img.Stretch = 'Uniform'; $img.Margin = '0,-4,8,-4'; $img.VerticalAlignment = 'Center'
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds($def.Delay)
    $t.Tag = @{ Img = $img; Frames = $frames; Frame = 0 }
    $t.Add_Tick({ param($s) $x = $s.Tag; $x.Frame = ($x.Frame + 1) % $x.Frames.Count; $x.Img.Source = $x.Frames[$x.Frame] })
    @{ Image = $img; Anim = $t }
}
