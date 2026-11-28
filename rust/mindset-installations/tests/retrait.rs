//! Le retrait d'une appli retirée de la suite sur PC (Evermind, Mindset 3.1.1), sur un FAUX PC : tout sous le dossier
//! d'essai (programmes, données, %LOCALAPPDATA%, %TEMP%, Bureau, menu Démarrer), les entrées « Run » en mémoire
//! (faux poste), le faux mini-installateur et le faux Windows. Rien ne touche le vrai PC.

use mindset_installations::BlocInstallations;
use mindset_installations::installations::enregistrer;
use mindset_installations::poste::{FauxPoste, Poste};
use mindset_noyau::essai::Faux;
use mindset_noyau::installateur::EtatTache;
use mindset_noyau::retirees::retiree;
use mindset_noyau::{Appli, Bloc, Contexte, Effet, Effets, Lancement};
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

fn nevermind(racine: &Path) -> Appli {
    Appli {
        id: "nevermind".into(),
        genre: "rust".into(),
        nom: "Nevermind".into(),
        app_id: "JordanJacquot.Nevermind".into(),
        dossier_zip: "Nevermind".into(),
        exe: "Nevermind.exe".into(),
        mutex: r"Local\NevermindEssai-Instance".into(),
        donnees: racine.join(r"Anciennes\Nevermind").to_string_lossy().into_owned(),
        ..Default::default()
    }
}

fn message() -> &'static str {
    retiree("evermind").unwrap().message
}

struct Monde {
    ctx: Contexte,
    faux: Faux,
    poste: Arc<FauxPoste>,
    bloc: BlocInstallations,
    signaux: Vec<(String, Value)>,
}

impl Monde {
    fn nouveau(nom: &str) -> Monde {
        Monde::avec(nom, Lancement::default())
    }

    fn avec(nom: &str, l: Lancement) -> Monde {
        let (ctx, faux) = mindset_noyau::essai::contexte_avec(&format!("retrait-{nom}"), l);
        // (Evermind n'est plus dans la liste des applis)
        ctx.definir_applis(vec![nevermind(&faux.racine)]);
        ctx.ecrire_reglage("TachesRefaitesPour", json!("3.0.0"));
        let poste = Arc::new(FauxPoste::nouveau(&faux.racine));
        let _ = std::fs::create_dir_all(poste.lieu("Temp"));
        let bloc = BlocInstallations::pour_essai(poste.clone());
        // La tâche SYSTEM efface vraiment (dans le dossier d'essai) et répond
        faux.installateur.repondre(|d| match d["Action"].as_str() {
            Some("supprimer") => {
                let dest = d["Destination"].as_str().unwrap().to_string();
                match std::fs::remove_dir_all(&dest) {
                    Ok(()) => Some((true, dest)),
                    Err(e) => Some((false, format!("{dest} : {e}"))),
                }
            }
            _ => None,
        });
        Monde { ctx, faux, poste, bloc, signaux: Vec::new() }
    }

    /// Un lancement de Mindset : le bloc démarre, puis quelques tics (la réponse de la tâche est lue au suivant).
    fn lancer(&mut self) {
        let mut e = Effets::default();
        let b = &mut self.bloc;
        let ctx = &self.ctx;
        ctx.au_nom_de("installations", || b.demarrer(ctx, &mut e));
        self.pomper(e);
        for _ in 0..3 {
            self.tic();
        }
    }

    /// Mindset fermé puis relancé : un bloc neuf, sur le même PC.
    fn relancer(&mut self) {
        self.bloc = BlocInstallations::pour_essai(self.poste.clone());
        self.lancer();
    }

    fn pomper(&mut self, mut e: Effets) {
        while !e.0.is_empty() {
            let mut suite = Effets::default();
            for x in std::mem::take(&mut e.0) {
                match x {
                    Effet::Tache(t) => {
                        let id = t.id.clone();
                        let r = t.lancer();
                        let b = &mut self.bloc;
                        let ctx = &self.ctx;
                        ctx.au_nom_de("installations", || b.tache_finie(ctx, &id, r, &mut suite));
                    }
                    Effet::Signal { nom, donnees } => self.signaux.push((nom, donnees)),
                    _ => {}
                }
            }
            e = suite;
        }
    }

    fn tic(&mut self) {
        let mut e = Effets::default();
        let b = &mut self.bloc;
        let ctx = &self.ctx;
        ctx.au_nom_de("installations", || b.tic(ctx, &mut e));
        self.pomper(e);
    }

    fn bulles(&self) -> Vec<Value> {
        self.signaux.iter().filter(|(n, _)| n == "bulle").map(|(_, d)| d.clone()).collect()
    }

    fn programme(&self) -> PathBuf {
        self.ctx.dossiers.programmes.join("Evermind")
    }
    fn donnees_suite(&self) -> PathBuf {
        self.ctx.dossiers.donnees_suite.join("Evermind")
    }
    fn local(&self, d: &str) -> PathBuf {
        PathBuf::from(self.poste.localappdata()).join(d)
    }
    fn temp(&self, n: &str) -> PathBuf {
        self.poste.lieu("Temp").join(n)
    }
    fn faites(&self) -> Option<Value> {
        self.ctx.reglage("ApplisRetirees")
    }

    /// Evermind installé et géré par Mindset, avec tout ce qu'il laisse sur un PC.
    fn poser_evermind(&self) {
        let p = self.programme();
        ecrire(&p.join("Evermind.exe"), "exe");
        ecrire(&p.join("Mindset.exe"), "hote");
        ecrire(&p.join(r"fichiers\Evermind.ps1"), "$AppVersion = '2.5.0'\n");
        let pt = p.to_string_lossy().into_owned();
        enregistrer(&self.ctx, "evermind", Some(&pt), true);
        self.ctx.donnees().ecrire_suite_appli("evermind", Some(&pt));
        self.ctx.ecrire_reglage("Demarrage", json!(["evermind", "nevermind"]));
        // ses données : celles de la suite (la voix, 772 Mo chez Jordan), %LOCALAPPDATA%\Mindset\Evermind, l'ancien
        ecrire(&self.donnees_suite().join(r"voix\whisper\ggml-small.bin"), "modele");
        ecrire(&self.donnees_suite().join("agenda.json"), "[]");
        ecrire(&self.local(r"Mindset\Evermind\journal.txt"), "x");
        ecrire(&self.local(r"Evermind\reglages.json"), "{}");
        // son profil WebView2 dans les données de la suite
        ecrire(&self.ctx.dossiers.donnees_suite.join(r"WebView2\EBWebView\WV2Profile_evermind\Cookies"), "c");
        // lancement avec Windows, raccourcis (menu Démarrer de Mindset, Bureau)
        self.poste.poser_run("Evermind", Some(&format!("\"{pt}\\Mindset.exe\" -Demarrage")));
        self.poste.poser_run("Autre", Some(r#""C:\Autre\Autre.exe""#));
        let hote = format!(r"{pt}\Mindset.exe");
        self.poste.poser_raccourci(&self.poste.lieu(r"Menu\Mindset\Evermind.lnk"), &hote, &format!("{hote},0"), "x");
        self.poste.poser_raccourci(&self.poste.lieu(r"Bureau\Evermind.lnk"), &format!(r"{pt}\Evermind.exe"), "", "");
        self.poste.poser_raccourci(&self.poste.lieu(r"Bureau\Autre.lnk"), r"C:\Autre\Autre.exe", "", "");
        // %TEMP%
        ecrire(&self.temp(r"Evermind-maj\Evermind.zip"), "zip");
        ecrire(&self.temp("evermind-1234.wav"), "wav");
        ecrire(&self.temp("evermind-1234-texte"), "t");
        ecrire(&self.temp(r"evermind-pack-1a2b3c4d\pack.json"), "{}");
        ecrire(&self.temp("autre-1234.wav"), "pas à lui");
    }

    fn tout_est_parti(&self) {
        for d in [
            self.programme(),
            self.donnees_suite(),
            self.local(r"Mindset\Evermind"),
            self.local("Evermind"),
            self.ctx.dossiers.donnees_suite.join(r"WebView2\EBWebView\WV2Profile_evermind"),
            self.temp("Evermind-maj"),
            self.temp("evermind-1234.wav"),
            self.temp("evermind-1234-texte"),
            self.temp("evermind-pack-1a2b3c4d"),
            self.poste.lieu(r"Menu\Mindset\Evermind.lnk"),
            self.poste.lieu(r"Bureau\Evermind.lnk"),
        ] {
            assert!(std::fs::symlink_metadata(&d).is_err(), "reste : {}", d.display());
        }
        assert!(self.temp("autre-1234.wav").exists(), "un fichier d'un autre programme reste");
        assert!(self.poste.lieu(r"Bureau\Autre.lnk").exists());
        assert_eq!(self.poste.run(), vec![("Autre".to_string(), Some(r#""C:\Autre\Autre.exe""#.to_string()))]);
        assert_eq!(self.ctx.reglage("Demarrage"), Some(json!(["nevermind"])));
        assert!(mindset_installations::installations::entree(&self.ctx, "evermind").is_none());
        assert!(self.ctx.donnees().suite().applis.iter().all(|(i, _)| i != "evermind"));
    }
}

impl Drop for Monde {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.faux.racine);
    }
}

fn ecrire(f: &Path, t: &str) {
    std::fs::create_dir_all(f.parent().unwrap()).unwrap();
    std::fs::write(f, t).unwrap();
}

/// Evermind installé par Mindset, ses données, l'ancien dossier, sa valeur « Run », ses fichiers temporaires : tout
/// est effacé, par la tâche SYSTEM (jamais la demande de Windows), et le message est montré une seule fois.
#[test]
fn tout_est_retire_et_dit_une_fois() {
    let mut m = Monde::nouveau("tout");
    m.poser_evermind();
    m.lancer();
    let d = m.faux.installateur.deposees();
    assert_eq!(d.len(), 1, "{d:?}");
    assert_eq!(d[0]["Action"], "supprimer");
    assert_eq!(d[0]["Destination"], m.programme().to_string_lossy().as_ref());
    assert_eq!(d[0]["Exe"], "Evermind.exe");
    assert!(m.faux.installateur.directs().is_empty(), "jamais la demande de Windows");
    m.tout_est_parti();
    let b = m.bulles();
    assert_eq!(b.len(), 1, "{b:?}");
    assert_eq!(b[0]["texte"], message());
    assert_eq!(m.faites(), Some(json!(["evermind"])));
    let lignes = m.faux.donnees.lignes();
    assert!(lignes.iter().any(|l| l.starts_with("Evermind est retiré de ce PC")), "{lignes:?}");
    // (plus aucune carte : Evermind n'est ni dans la liste ni dans les installations publiées)
    assert!(m.ctx.lu("installations").unwrap().get("evermind").is_none());
    // Lancement suivant : rien à faire, pas de message
    m.relancer();
    assert_eq!(m.bulles().len(), 1, "le message n'est montré qu'une fois");
    assert_eq!(m.faux.installateur.deposees().len(), 1);
}

/// Sans Evermind sur le PC : rien ne se passe, pas de message, rien de noté.
#[test]
fn sans_evermind_rien_ne_se_passe() {
    let mut m = Monde::nouveau("absente");
    ecrire(&m.temp("autre-1.wav"), "x");
    m.poste.poser_run("Autre", Some(r"C:\Autre\Autre.exe"));
    m.lancer();
    m.relancer();
    assert!(m.bulles().is_empty());
    assert!(m.faux.installateur.deposees().is_empty());
    assert!(m.faites().is_none());
    assert!(m.temp("autre-1.wav").exists());
    assert_eq!(m.poste.run().len(), 1);
    assert!(m.faux.donnees.lignes().iter().all(|l| !l.contains("Evermind")), "{:?}", m.faux.donnees.lignes());
}

/// Une copie d'Evermind à part, que Mindset n'a jamais connue (son ancien dossier de données seulement) : pas touchée.
#[test]
fn copie_a_part_jamais_connue_pas_touchee() {
    let mut m = Monde::nouveau("a-part");
    ecrire(&m.local(r"Evermind\reglages.json"), "{}");
    m.poste.poser_run("Evermind", Some(r"C:\Ailleurs\Evermind.exe"));
    m.lancer();
    assert!(m.local(r"Evermind\reglages.json").exists());
    assert_eq!(m.poste.run().len(), 1);
    assert!(m.bulles().is_empty());
}

/// Evermind ouvert : prié de quitter d'abord ; rien n'est effacé tant qu'il tourne (10 s au plus), puis ses
/// programmes sont arrêtés par leur chemin.
#[test]
fn evermind_ouvert_ferme_d_abord() {
    let mut m = Monde::nouveau("ouvert");
    m.poser_evermind();
    let r = retiree("evermind").unwrap();
    m.faux.systeme.poser_verrou(r.mutex, true);
    let hote = m.programme().join("Mindset.exe").to_string_lossy().into_owned();
    m.faux.systeme.ajouter_processus(700, &hote, 1);
    let aide = m.donnees_suite().join(r"voix\whisper-server.exe").to_string_lossy().into_owned();
    m.faux.systeme.ajouter_processus(701, &aide, 1);
    m.lancer();
    assert!(m.donnees_suite().join("quitter.demande").exists(), "prié de quitter proprement");
    assert!(m.programme().exists() && m.donnees_suite().exists(), "rien d'effacé pendant qu'il tourne");
    assert!(m.faux.installateur.deposees().is_empty());
    // Il se ferme de lui-même (son verrou rendu, son programme fini) : le retrait suit
    m.faux.systeme.poser_verrou(r.mutex, false);
    m.faux.systeme.retirer_processus(700);
    m.ctx.avancer(Duration::from_secs(1));
    m.tic();
    m.tic();
    assert_eq!(m.faux.systeme.arretes(), vec![701], "son programme d'aide est arrêté par son chemin");
    m.tout_est_parti();
    assert_eq!(m.bulles().len(), 1);
}

/// Evermind qui ne se ferme pas : après 10 s, ses programmes sont arrêtés.
#[test]
fn evermind_qui_ne_se_ferme_pas_est_arrete() {
    let mut m = Monde::nouveau("bloque");
    m.poser_evermind();
    let hote = m.programme().join("Mindset.exe").to_string_lossy().into_owned();
    m.faux.systeme.ajouter_processus(800, &hote, 1);
    m.lancer();
    assert!(m.programme().exists());
    m.ctx.avancer(Duration::from_secs(11));
    m.tic();
    m.tic();
    assert_eq!(m.faux.systeme.arretes(), vec![800]);
    m.tout_est_parti();
}

/// Un fichier ouvert dans ses données : le reste est effacé, rien n'est dit, et tout est repris au lancement suivant.
#[cfg(windows)]
#[test]
fn fichier_ouvert_repris_au_lancement_suivant() {
    use std::os::windows::fs::OpenOptionsExt;
    let mut m = Monde::nouveau("verrouille");
    m.poser_evermind();
    let f = m.donnees_suite().join(r"voix\whisper\ggml-small.bin");
    let ouvert = std::fs::OpenOptions::new().read(true).share_mode(0).open(&f).unwrap();
    m.lancer();
    assert!(f.exists(), "le fichier ouvert reste");
    assert!(!m.programme().exists() && !m.local("Evermind").exists(), "le reste est effacé");
    assert!(m.bulles().is_empty(), "pas fini : pas de message");
    assert!(m.faites().is_none());
    assert!(m.faux.donnees.lignes().iter().any(|l| l.contains("repris au prochain lancement")));
    drop(ouvert);
    m.relancer();
    m.tout_est_parti();
    assert_eq!(m.bulles().len(), 1);
    assert_eq!(m.faites(), Some(json!(["evermind"])));
}

/// La tâche SYSTEM qui refuse : rien n'est dit, et jamais de demande de Windows à la place ; repris au lancement
/// suivant.
#[test]
fn tache_qui_refuse_repris_sans_demande_de_windows() {
    let mut m = Monde::nouveau("refus");
    m.poser_evermind();
    m.faux.installateur.repondre(|_| Some((false, "refusé (essai)".into())));
    m.lancer();
    assert!(m.programme().exists());
    assert!(m.faux.installateur.directs().is_empty(), "jamais la demande de Windows");
    assert!(m.bulles().is_empty());
    assert!(m.faites().is_none());
    // (installations.json garde l'entrée tant que le programme est là : il est retrouvé au lancement suivant)
    assert!(mindset_installations::installations::entree(&m.ctx, "evermind").is_some());
    m.faux.installateur.repondre(|d| {
        let dest = d["Destination"].as_str().unwrap().to_string();
        std::fs::remove_dir_all(&dest).ok().map(|_| (true, dest))
    });
    m.relancer();
    m.tout_est_parti();
    assert_eq!(m.bulles().len(), 1);
}

/// Sans la tâche SYSTEM (et sans les droits) : jamais de demande de Windows ; Mindset efface lui-même ce qu'il peut.
#[test]
fn sans_la_tache_pas_de_demande_de_windows() {
    let mut m = Monde::nouveau("sans-tache");
    m.poser_evermind();
    m.faux.installateur.poser_etat(EtatTache::Absente);
    m.lancer();
    assert!(m.faux.installateur.directs().is_empty(), "jamais la demande de Windows");
    assert!(m.faux.installateur.deposees().is_empty());
    m.tout_est_parti();
}

/// Mindset administrateur : il efface lui-même, sans la tâche ni demande de Windows.
#[test]
fn mindset_administrateur_efface_lui_meme() {
    let mut m = Monde::avec("admin", Lancement { admin: true, ..Default::default() });
    m.poser_evermind();
    m.lancer();
    assert!(m.faux.installateur.directs().is_empty() && m.faux.installateur.deposees().is_empty());
    m.tout_est_parti();
    assert_eq!(m.bulles().len(), 1);
}

#[cfg(windows)]
fn jonction(lien: &Path, vers: &Path) {
    use std::os::windows::process::CommandExt;
    std::fs::create_dir_all(lien.parent().unwrap()).unwrap();
    let ok = std::process::Command::new("cmd.exe")
        .args(["/c", "mklink", "/J", &lien.to_string_lossy(), &vers.to_string_lossy()])
        .creation_flags(0x0800_0000)
        .output()
        .unwrap()
        .status
        .success();
    assert!(ok, "jonction impossible");
}

/// Un lien (point de jonction) dans ses données, et à la place de son ancien dossier : le lien part, ce qu'il vise
/// n'est jamais touché.
#[cfg(windows)]
#[test]
fn un_lien_dans_les_donnees_la_cible_reste() {
    let mut m = Monde::nouveau("lien");
    m.poser_evermind();
    let precieux = m.faux.racine.join("Precieux");
    ecrire(&precieux.join("garder.txt"), "à garder");
    let autre = m.faux.racine.join("Autre");
    ecrire(&autre.join("garder.txt"), "à garder");
    jonction(&m.donnees_suite().join(r"voix\lien"), &precieux);
    let _ = std::fs::remove_dir_all(m.local("Evermind"));
    jonction(&m.local("Evermind"), &autre);
    m.lancer();
    assert!(precieux.join("garder.txt").exists(), "la cible du lien n'est pas touchée");
    assert!(autre.join("garder.txt").exists(), "la cible du lien n'est pas touchée");
    m.tout_est_parti();
}

/// La copie non gérée que Mindset ouvrait : effacée si elle est clairement à lui ; avec d'autres fichiers à sa racine,
/// pas touchée.
#[test]
fn copie_non_geree_seulement_si_clairement_a_lui() {
    for (nom, en_plus, effacee) in [("copie-sure", None, true), ("copie-autre", Some("mes-notes.txt"), false)] {
        let mut m = Monde::nouveau(nom);
        let d = m.poste.lieu(r"Documents\Evermind");
        ecrire(&d.join("Evermind.exe"), "exe");
        ecrire(&d.join(r"fichiers\Evermind.ps1"), "$AppVersion = '2.5.0'\n");
        ecrire(&d.join("LISEZMOI.txt"), "x");
        if let Some(n) = en_plus {
            ecrire(&d.join(n), "à moi");
        }
        enregistrer(&m.ctx, "evermind", Some(&d.to_string_lossy()), false);
        m.lancer();
        assert_eq!(!d.exists(), effacee, "{nom}");
        if !effacee {
            assert!(d.join("mes-notes.txt").exists() && d.join("Evermind.exe").exists());
        }
        assert!(m.faux.installateur.deposees().is_empty(), "pas de programme géré : rien pour la tâche");
        assert!(mindset_installations::installations::entree(&m.ctx, "evermind").is_none());
        assert_eq!(m.bulles().len(), 1);
    }
}

/// Un dossier « Evermind » qui n'est ni géré par Mindset ni connu de lui (dans Documents) : jamais touché, même
/// quand Evermind géré est retiré.
#[test]
fn dossier_evermind_inconnu_pas_touche() {
    let mut m = Monde::nouveau("inconnu");
    m.poser_evermind();
    let d = m.poste.lieu(r"Documents\Evermind");
    ecrire(&d.join("Evermind.exe"), "exe");
    ecrire(&d.join(r"fichiers\Evermind.ps1"), "$AppVersion = '1.0.0'\n");
    m.lancer();
    assert!(d.join("Evermind.exe").exists() && d.join(r"fichiers\Evermind.ps1").exists());
    assert!(!m.programme().exists());
}

/// Evermind encore dans la liste des applis (un test qui le prend comme fausse appli) : pas retiré.
#[test]
fn encore_dans_la_liste_pas_retire() {
    let mut m = Monde::nouveau("liste");
    m.poser_evermind();
    let r = retiree("evermind").unwrap();
    let mut applis = vec![nevermind(&m.faux.racine)];
    applis.push(r.appli(&m.poste.localappdata()));
    m.ctx.definir_applis(applis);
    m.lancer();
    assert!(m.programme().exists());
    assert!(m.bulles().is_empty());
}
