# Tests de GitHub ciblés (.github\workflows\tests.yml, job « Quoi tester ») : à chaque envoi, seulement ce que les
# fichiers changés touchent. Le reste a déjà été vérifié aux envois d'avant.
#
#   & .\outils\tests-cibles.ps1 -Avant <commit> -Apres <commit> [-Complet] [-Sortie <fichier GITHUB_OUTPUT>]
#
# Mode complet (tout, comme avant) : -Complet (lancement à la main), commit d'avant absent ou introuvable (nouvelle
# branche, historique réécrit), ou un fichier qui concerne tout (Cargo.lock, Cargo.toml du workspace, rust-toolchain.toml,
# deny.toml, rust\.cargo, .github), le numéro de version (commit de outils\publier.ps1 et outils\version-rust.ps1), un
# fichier livré dans le zip de Mindset en Rust (outils\contenu-rust.ps1), ou un outil qui ne sert qu'au mode complet
# (construction de publication, zip, runtime C, mise à jour depuis 2.18).
#
# Rust : les crates qui contiennent un fichier changé (ou qui lisent un fichier changé hors de leur dossier, voir
# $LusParLesCrates), plus toutes celles qui en dépendent dans le workspace (lu dans les Cargo.toml).
# PowerShell : chaque script de test se lance si un fichier qu'il lit ou charge a changé ($Etapes).
#
# Rend (dans -Sortie, sinon à l'écran) :
#   complet = true ou false ; raison = pourquoi
#   crates  = les crates à tester, séparées par des espaces ; paquets = les mêmes en « -p a -p b »
#   etapes  = les étapes à lancer, entourées d'espaces (« contains(..., ' securite ') » dans tests.yml)
param([string]$Avant = '', [string]$Apres = 'HEAD', [switch]$Complet, [string]$Sortie = '')
$ErrorActionPreference = 'Stop'
$racine = Split-Path $PSScriptRoot -Parent

# ---------------------------------------------------------------------------------------------------------------------
# Les tables (chemins relatifs au dépôt, avec « / » ; expressions régulières lues depuis le début du chemin)
# ---------------------------------------------------------------------------------------------------------------------

# Un de ces fichiers changé : mode complet
$ToutRetester = @(
    '\.github/'
    'rust/Cargo\.lock$', 'rust/Cargo\.toml$', 'rust/rust-toolchain\.toml$', 'rust/deny\.toml$', 'rust/\.cargo/'
    # (le zip de Mindset en Rust : outils\contenu-rust.ps1, Copies et Cles)
    'Mindset/LISEZMOI\.txt$', 'Mindset/fichiers/apps\.json$', 'Mindset/fichiers/apps-liste\.txt$', 'Mindset/fichiers/Mindset\.ico$'
    'Mindset/fichiers/installer-admin\.ps1$', 'Mindset/fichiers/cles-publiques/'
    # (les outils qui ne servent qu'au mode complet : construction de publication, zip, runtime C, version suivante,
    # zip accepté par les anciens Mindset, mise à jour depuis 2.18)
    'outils/contenu-rust\.ps1$', 'outils/construire-rust\.ps1$', 'outils/zip-rust\.ps1$', 'outils/verifier-zip-rust\.ps1$'
    'outils/verifier-sans-essai\.ps1$', 'outils/verifier-imports\.ps1$', 'outils/version-rust\.ps1$'
    'outils/tester-zip-anciens\.ps1$', 'outils/tester-maj-rust\.ps1$', 'outils/tests-cibles\.ps1$'
)

# Les fichiers hors de son dossier qu'une crate lit (build.rs, include_str!, tests qui lisent le dépôt)
$LusParLesCrates = [ordered]@{
    'Mindset/fichiers/'                       = @('desinstalleur', 'mindset-installateur', 'mindset-horloge', 'mindset-liste', 'mindset-appli')
    'cas/'                                    = @('mindset-installateur')
    'rust/mindset-installateur/tests/cle-de-test/' = @('suite-commun', 'desinstalleur', 'mindset-publications')
    'rust/mindset-appli/ui/'                  = @('mindset-console')
    'rust/[^/]+/src/lib\.rs$'                 = @('mindset-appli')
}

# Le PowerShell de Mindset (Mindset.ps1 et ses modules) : la plupart des tests le chargent en entier ou en lisent des
# fonctions (Get-Lignes, AST), parfois en parcourant tout le dossier modules. Prudence : tout le dossier compte.
$M = 'Mindset/fichiers/'
$Etapes = [ordered]@{
    'analyse'           = @('Mindset/')
    'verifier-tauri'    = @('outils/tester-verifier-tauri\.ps1$', 'outils/verifier-tauri\.ps1$', 'outils/essais-tauri/', 'docs/regles-tauri\.md$')
    'securite'          = @('outils/tester-securite\.ps1$', $M, 'cas/', 'temoin/', 'docs/contrat-appli\.md$', 'outils/installer-admin-powershell\.ps1$', 'outils/cle\.ps1$', 'outils/signer\.ps1$', 'outils/banc-suite-commun\.ps1$')
    'renommage'         = @('outils/tester-renommage\.ps1$', $M)
    'donnees'           = @('outils/tester-donnees\.ps1$', $M)
    'liste'             = @('outils/tester-liste\.ps1$', $M, 'outils/cle\.ps1$', 'outils/signer\.ps1$', 'outils/publier-liste\.ps1$')
    'desinstallation'   = @('outils/tester-desinstallation\.ps1$', $M, 'cas/', 'docs/regles-tauri\.md$', 'outils/desinstalleur\.(cs|manifest)$', 'outils/construire\.ps1$', 'outils/lanceur\.(cs|manifest)$', 'outils/installer-admin-powershell\.ps1$')
    'installer'         = @('outils/tester-installer\.ps1$', $M, 'cas/', 'temoin/', 'outils/installer-admin-powershell\.ps1$')
    'mini-installateur' = @('outils/tester-mini-installateur\.ps1$', $M, 'cas/')
    'processus'         = @('outils/tester-processus\.ps1$', $M, 'cas/', 'outils/installer-admin-powershell\.ps1$')
    'contrat'           = @('outils/tester-contrat\.ps1$', $M, 'temoin/', 'docs/contrat-appli\.md$', 'outils/construire\.ps1$', 'outils/icone\.ps1$', 'outils/lanceur\.(cs|manifest)$', 'outils/desinstalleur\.(cs|manifest)$')
    'raccourcis'        = @('outils/tester-raccourcis\.ps1$', $M)
    'mises-a-jour'      = @('outils/tester-mises-a-jour\.ps1$', $M, 'cas/', 'outils/essai-maj-console\.ps1$', 'outils/installer-admin-powershell\.ps1$')
    'maj-demarrage'     = @('outils/tester-maj-demarrage\.ps1$', $M)
    'journaux'          = @('outils/tester-journaux\.ps1$', $M, 'outils/lanceur\.(cs|manifest)$')
    'fenetre-console'   = @('outils/tester-fenetre-console\.ps1$', $M)
    'bascule-admin'     = @('outils/tester-bascule-admin\.ps1$', $M)
    # (côté Rust)
    'tauri'             = @('outils/verifier-tauri\.ps1$', 'docs/regles-tauri\.md$')
    'banc'              = @('outils/banc-suite-commun\.ps1$', 'Mindset/fichiers/modules/')
}
# Les étapes qui dépendent aussi d'une crate (elle-même ou une de ses dépendances changée)
$EtapesParCrate = [ordered]@{
    'desinstallation' = 'desinstalleur'      # (tester-desinstallation.ps1 construit rust\desinstalleur et le teste)
    'tauri'           = 'mindset-appli'
    'appli-essai'     = 'mindset-appli'
    'suite-commun-seul' = 'suite-commun'
    'banc'            = 'banc-essai'
}

# ---------------------------------------------------------------------------------------------------------------------
# Git : seul son code de sortie compte
function Invoke-Git([string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $avant = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false); $s = @(& git -C $racine -c core.quotepath=false @Arguments 2>$null) }
    finally { [Console]::OutputEncoding = $avant }
    @{ Code = $LASTEXITCODE; Lignes = @($s | ForEach-Object { "$_" }) }
}

function Test-Chemin([string]$Chemin, [string[]]$Motifs) {
    foreach ($m in $Motifs) { if ($Chemin -match "^$m") { return $true } }
    $false
}

# Les crates du workspace et leurs dépendances internes (path = "../x")
$crates = [ordered]@{}
$ws = [IO.File]::ReadAllText((Join-Path $racine 'rust/Cargo.toml'))
$membres = [regex]::Match($ws, '(?s)members\s*=\s*\[(.*?)\]').Groups[1].Value
foreach ($m in [regex]::Matches($membres, '"([^"]+)"')) {
    $nom = $m.Groups[1].Value
    $toml = [IO.File]::ReadAllText((Join-Path $racine "rust/$nom/Cargo.toml"))
    $paquet = [regex]::Match($toml, '(?m)^name\s*=\s*"([^"]+)"').Groups[1].Value
    $deps = @([regex]::Matches($toml, 'path\s*=\s*"\.\./([^"/]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $crates[$nom] = @{ Paquet = $paquet; Deps = $deps }
}

$raison = ''
$changes = @()
if ($Complet) { $raison = 'lancement à la main, mode complet demandé' }
elseif (-not $Avant -or $Avant -match '^0+$') { $raison = "pas de commit d'avant (nouvelle branche ?)" }
elseif ((Invoke-Git @('cat-file', '-e', "$Avant^{commit}")).Code) { $raison = "commit d'avant $Avant introuvable (historique réécrit ?)" }
else {
    $d = Invoke-Git @('diff', '--name-only', '--no-renames', $Avant, $Apres)
    if ($d.Code) { $raison = "git diff $Avant $Apres a échoué" }
    else {
        $changes = @($d.Lignes | Where-Object { $_ })
        $tout = @($changes | Where-Object { Test-Chemin $_ $ToutRetester })
        if ($tout.Count) { $raison = "fichier qui concerne tout : $(($tout | Select-Object -First 3) -join ', ')" }
        else {
            # Le numéro de version (outils\publier.ps1 : $AppVersion de Mindset.ps1 ; outils\version-rust.ps1 : aussi la
            # ligne version de [package] de mindset-appli et Cargo.lock, déjà dans $ToutRetester)
            $v = Invoke-Git @('diff', '--unified=0', $Avant, $Apres, '--', 'Mindset/fichiers/Mindset.ps1', 'rust/mindset-appli/Cargo.toml', 'outils/lanceur.cs')
            if (@($v.Lignes | Where-Object { $_ -match '^[+-](\$AppVersion\s*=|version\s*=|.*Assembly(File)?Version\()' }).Count) { $raison = 'numéro de version changé' }
        }
    }
}
$estComplet = [bool]$raison
if (-not $estComplet) { $raison = "$($changes.Count) fichier(s) changé(s) depuis $Avant" }

# Les crates touchées, puis celles qui en dépendent (jusqu'à ne plus rien ajouter)
$touchees = New-Object Collections.Generic.HashSet[string]
if ($estComplet) { foreach ($n in $crates.Keys) { [void]$touchees.Add($n) } }
else {
    foreach ($c in $changes) {
        if ($c -match '^rust/([^/]+)/' -and $crates.Contains($Matches[1])) { [void]$touchees.Add($Matches[1]) }
        foreach ($k in $LusParLesCrates.Keys) { if ($c -match "^$k") { foreach ($n in $LusParLesCrates[$k]) { [void]$touchees.Add($n) } } }
    }
    do {
        $ajout = $false
        foreach ($n in $crates.Keys) {
            if (-not $touchees.Contains($n) -and @($crates[$n].Deps | Where-Object { $touchees.Contains($_) }).Count) { [void]$touchees.Add($n); $ajout = $true }
        }
    } while ($ajout)
}
$liste = @($crates.Keys | Where-Object { $touchees.Contains($_) } | ForEach-Object { $crates[$_].Paquet })

# Les étapes
$aLancer = New-Object Collections.Generic.List[string]
foreach ($e in $Etapes.Keys) {
    if ($estComplet -or @($changes | Where-Object { Test-Chemin $_ $Etapes[$e] }).Count) { $aLancer.Add($e) }
}
foreach ($e in $EtapesParCrate.Keys) {
    if (-not $aLancer.Contains($e) -and ($estComplet -or $touchees.Contains($EtapesParCrate[$e]))) { $aLancer.Add($e) }
}
if ($liste.Count) { $aLancer.Add('rust'); $aLancer.Add('plugins') }
if ($estComplet) { $aLancer.Add('complet') }

$texte = "complet=$($estComplet.ToString().ToLower())`nraison=$raison`ncrates=$($liste -join ' ')`npaquets=$(($liste | ForEach-Object { "-p $_" }) -join ' ')`netapes= $($aLancer -join ' ') `n"
if ($Sortie) { [IO.File]::AppendAllText($Sortie, $texte) }
Write-Host "Mode : $(if ($estComplet) { 'complet' } else { 'ciblé' }) ($raison)"
if (-not $estComplet -and $changes.Count) { Write-Host "Fichiers changés : $(($changes | Select-Object -First 20) -join ', ')$(if ($changes.Count -gt 20) { ' ...' })" }
Write-Host "Crates à tester : $(if ($liste.Count) { $liste -join ', ' } else { 'aucune' })"
Write-Host "Étapes : $(if ($aLancer.Count) { $aLancer -join ', ' } else { 'aucune (seulement les vérifications rapides)' })"
if ($env:GITHUB_STEP_SUMMARY) {
    [IO.File]::AppendAllText($env:GITHUB_STEP_SUMMARY, "**Mode $(if ($estComplet) { 'complet' } else { 'ciblé' })** : $raison`n`nCrates : $(if ($liste.Count) { $liste -join ', ' } else { 'aucune' })`n`nÉtapes : $($aLancer -join ', ')`n")
}
# (le code de sortie du dernier git, par exemple « introuvable », ne doit pas devenir celui de l'étape)
exit 0

# Un git qui a échoué plus haut (commit d'avant introuvable) ne doit pas faire échouer l'étape : le choix est fait.
exit 0
