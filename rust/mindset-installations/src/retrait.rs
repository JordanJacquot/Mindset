//! Le retrait d'une appli retirée de la suite sur PC (`mindset_noyau::retirees`, Mindset 3.1.1) : au lancement, sans
//! aucune question, sur un PC où Mindset l'a installée ou en a gardé la trace.
//!
//! L'ordre :
//! 1. elle est ouverte (son verrou, ou un programme qui tourne depuis son dossier) : priée de quitter
//!    (`quitter.demande`), puis, après [`DELAI_FERMETURE_RETRAIT`], ses programmes sont arrêtés (trouvés par leur
//!    chemin) ;
//! 2. ses programmes d'aide lancés depuis ses dossiers de données sont arrêtés (par leur chemin) ;
//! 3. son dossier de programme (`<programmes>\<Nom>`, protégé) est effacé : par la tâche SYSTEM de Mindset (jamais de
//!    demande de Windows : sans la tâche, la demande est abandonnée), ou par Mindset lui-même quand il a les droits
//!    (ou que le dossier n'est pas protégé) ;
//! 4. le reste : la copie non gérée que Mindset ouvrait (seulement si elle est clairement à elle), ses dossiers de
//!    données, son profil WebView2, ses fichiers dans %TEMP%, ses valeurs « Run » qui ne lancent plus rien, ses
//!    raccourcis qui ne mènent plus nulle part, son entrée de installations.json et de suite.json, le réglage
//!    « Demarrage » ;
//! 5. tout est parti : le réglage `ApplisRetirees` la note, et la bulle le dit, une seule fois. Il reste quelque chose
//!    (un fichier ouvert, la tâche qui ne répond pas) : rien n'est dit, tout est repris au lancement suivant (chaque
//!    étape refaite sur ce qui reste n'abîme rien).
//!
//! Sécurité : seulement des chemins construits depuis les dossiers connus et les noms de la description embarquée ;
//! un lien (jonction, lien symbolique) est retiré seul, jamais suivi ; un dossier sous un lien ou dans un dossier de
//! Windows est laissé tel quel (noté au journal).

use serde_json::{Value, json};
use std::path::Path;
use std::time::Duration;

use mindset_noyau::retirees::{AppliRetiree, RETIREES};
use mindset_noyau::{Appli, Contexte, Effets, signaux};
use suite_commun::chemins;

use crate::admin::Fin;
use crate::copies;
use crate::installations::{enregistrer, entree, suite_dir};
use crate::poste::Poste;
use crate::regles::{cible_run, dans_ou_egal, dossier_appli, dossier_sur, dossier_travail, est_lien, joindre};
use crate::{BlocInstallations, demarrage_appli};

/// Le réglage qui garde les applis déjà retirées de ce PC (une liste d'id).
pub const REGLAGE: &str = "ApplisRetirees";
/// Le temps laissé à l'appli pour se fermer d'elle-même.
pub const DELAI_FERMETURE_RETRAIT: Duration = Duration::from_secs(10);

/// Où en est le retrait en cours.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Phase {
    /// Priée de quitter, depuis ce moment
    Fermeture(Duration),
    /// Son dossier de programme est demandé à la tâche SYSTEM
    Programme,
}

/// Le retrait en cours (un à la fois).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnCours {
    pub id: String,
    pub phase: Phase,
}

fn existe(p: &str) -> bool {
    !p.is_empty() && std::fs::symlink_metadata(p).is_ok()
}

/// Les applis déjà retirées de ce PC (le réglage).
pub fn faites(ctx: &Contexte) -> Vec<String> {
    match ctx.reglage(REGLAGE) {
        Some(Value::Array(l)) => l.iter().filter_map(|v| v.as_str().map(str::to_string)).collect(),
        _ => Vec::new(),
    }
}

/// Son dossier de programme géré : `<programmes>\<Nom>`.
fn dossier_programme(ctx: &Contexte, r: &AppliRetiree) -> String {
    joindre(&ctx.dossiers.programmes.to_string_lossy(), r.nom)
}

/// Ses dossiers de données : celui de la suite, puis ceux de %LOCALAPPDATA% (sans doublon).
fn dossiers_donnees(ctx: &Contexte, poste: &dyn Poste, r: &AppliRetiree) -> Vec<String> {
    let mut l = vec![joindre(&suite_dir(ctx), r.nom)];
    let local = poste.localappdata();
    if !local.is_empty() {
        for d in r.donnees_locales {
            l.push(joindre(&local, d));
        }
    }
    let mut r: Vec<String> = Vec::new();
    for d in l {
        if !d.is_empty() && !r.iter().any(|x| chemins::egal(x, &d)) {
            r.push(d);
        }
    }
    r
}

/// La copie non gérée que Mindset ouvrait (installations.json), s'il y en a une.
fn copie_connue(ctx: &Contexte, r: &AppliRetiree) -> Option<String> {
    entree(ctx, r.id)
        .filter(|e| !e.gere && !e.dossier.is_empty() && !chemins::egal(&e.dossier, &dossier_programme(ctx, r)))
        .map(|e| e.dossier)
}

/// Une copie non gérée n'est effacée que si elle est clairement à elle : son programme et son script, rien d'autre à
/// sa racine que ce qu'une copie contient, ni dépôt Git, ni lien, ni dossier de Windows, ni un dossier de Mindset.
fn copie_sure(ctx: &Contexte, poste: &dyn Poste, r: &AppliRetiree, a: &Appli, dossier: &str) -> bool {
    let Ok(d) = chemins::chemin_complet(dossier.trim_end_matches('\\')) else { return false };
    let p = chemins::parent(&d);
    if p.is_empty() || chemins::parent(p).is_empty() {
        return false;
    }
    let texte = |p: &Path| p.to_string_lossy().into_owned();
    for mindset in [texte(&ctx.dossiers.programmes), texte(&ctx.dossiers.donnees_suite), texte(&ctx.dossiers.mindset)] {
        if dans_ou_egal(&d, &mindset) || dans_ou_egal(&mindset, &d) {
            return false;
        }
    }
    if !dossier_appli(&d, a) || dossier_travail(&d) || !dossier_sur(&d, &poste.dossiers_interdits()) {
        return false;
    }
    let Ok(l) = std::fs::read_dir(&d) else { return false };
    l.flatten().all(|e| {
        let n = e.file_name().to_string_lossy().into_owned();
        r.racine_copie.iter().any(|x| chemins::egal(x, &n))
    })
}

/// Reste-t-il une trace de Mindset à son sujet ? (Seulement alors elle est retirée : une copie à part, que Mindset
/// n'a jamais connue, n'est pas touchée.)
fn traces(ctx: &Contexte, poste: &dyn Poste, r: &AppliRetiree, a: &Appli) -> bool {
    let local_mindset = {
        let l = poste.localappdata();
        if l.is_empty() { String::new() } else { joindre(&l, &format!(r"Mindset\{}", r.nom)) }
    };
    existe(&dossier_programme(ctx, r))
        || entree(ctx, r.id).is_some()
        || ctx.donnees().suite().applis.iter().any(|(i, _)| i.eq_ignore_ascii_case(r.id))
        || demarrage_appli(ctx, r.id)
        || existe(&joindre(&suite_dir(ctx), r.nom))
        || existe(&local_mindset)
        || copies::raccourci_menu(poste, a).is_some_and(|l| existe(&l))
}

/// Efface un dossier sans jamais suivre un lien : le dossier lui-même est un lien, seul le lien part. `Ok(false)` :
/// laissé par prudence (sous un lien, ou dans un dossier de Windows).
fn effacer_dossier(d: &str, interdits: &[String]) -> std::io::Result<bool> {
    if !existe(d) {
        return Ok(true);
    }
    if est_lien(Path::new(d)) == Some(true) {
        return std::fs::remove_dir(d).or_else(|_| std::fs::remove_file(d)).map(|_| true);
    }
    if !dossier_sur(d, interdits) {
        return Ok(false);
    }
    copies::supprimer_sans_liens(Path::new(d)).map(|_| true)
}

impl BlocInstallations {
    fn retiree(&self, id: &str) -> Option<&'static AppliRetiree> {
        RETIREES.iter().find(|r| r.id == id)
    }

    fn appli_retiree(&mut self, ctx: &Contexte, r: &AppliRetiree) -> Appli {
        let poste = self.poste(ctx);
        r.appli(&poste.localappdata())
    }

    /// Les dossiers d'où ses programmes tournent : son programme géré, sa copie connue.
    fn dossiers_programmes(ctx: &Contexte, r: &AppliRetiree) -> Vec<String> {
        let mut l = vec![dossier_programme(ctx, r)];
        l.extend(copie_connue(ctx, r));
        l
    }

    /// Ses programmes qui tournent depuis ces dossiers (jamais Mindset lui-même).
    fn processus_dans(ctx: &Contexte, dossiers: &[String]) -> Vec<u32> {
        let tous = ctx.systeme().processus();
        let mien = ctx.dossiers.mindset.to_string_lossy().into_owned();
        let mut r: Vec<u32> = Vec::new();
        for d in dossiers {
            for p in mindset_noyau::systeme::dans_dossier(&tous, d, None, ctx.pid(), &mien) {
                if !r.contains(&p) {
                    r.push(p);
                }
            }
        }
        r
    }

    fn retiree_ouverte(ctx: &Contexte, r: &AppliRetiree) -> bool {
        (!r.mutex.is_empty() && ctx.systeme().verrou_existe(r.mutex))
            || !Self::processus_dans(ctx, &Self::dossiers_programmes(ctx, r)).is_empty()
    }

    /// Au lancement (premier tic) : la prochaine appli retirée qui a encore une trace sur ce PC.
    pub(crate) fn commencer_retraits(&mut self, ctx: &Contexte, effets: &mut Effets) {
        if self.retrait.is_some() || !self.complet(ctx) {
            return;
        }
        let faites = faites(ctx);
        for r in RETIREES {
            // (encore dans la liste des applis : seulement dans un test qui la prend comme fausse appli)
            if ctx.appli(r.id).is_some()
                || faites.iter().any(|f| f.eq_ignore_ascii_case(r.id))
                || self.retraits_tentes.contains(r.id)
            {
                continue;
            }
            let a = self.appli_retiree(ctx, r);
            let poste = self.poste(ctx);
            if !traces(ctx, &*poste, r, &a) {
                continue;
            }
            self.retraits_tentes.insert(r.id.to_string());
            ctx.journal(&format!("{} ne fait plus partie de la suite sur PC : retrait de ce PC", r.nom));
            if Self::retiree_ouverte(ctx, r) {
                copies::ecrire_demande_quitter(ctx, &a);
                ctx.journal(&format!("{} : fermeture demandée avant son retrait", r.nom));
                self.retrait = Some(EnCours { id: r.id.into(), phase: Phase::Fermeture(ctx.ecoule()) });
                return;
            }
            self.retrait = Some(EnCours { id: r.id.into(), phase: Phase::Programme });
            self.retirer_programme(ctx, effets, r);
            return;
        }
    }

    /// La minuterie : l'appli priée de quitter avant son retrait.
    pub(crate) fn suivre_retrait(&mut self, ctx: &Contexte, effets: &mut Effets) {
        let Some(EnCours { id, phase: Phase::Fermeture(debut) }) = self.retrait.clone() else { return };
        let Some(r) = self.retiree(&id) else {
            self.retrait = None;
            return;
        };
        let ouverte = Self::retiree_ouverte(ctx, r);
        if ouverte && ctx.ecoule().saturating_sub(debut) < DELAI_FERMETURE_RETRAIT {
            return;
        }
        if ouverte {
            ctx.journal(&format!("{} ne s'est pas fermé en 10 s : ses programmes sont arrêtés", r.nom));
        }
        self.retrait = Some(EnCours { id, phase: Phase::Programme });
        self.retirer_programme(ctx, effets, r);
    }

    /// Ses programmes arrêtés (par leur chemin), puis son dossier de programme effacé.
    fn retirer_programme(&mut self, ctx: &Contexte, effets: &mut Effets, r: &AppliRetiree) {
        let poste = self.poste(ctx);
        let mut dossiers = Self::dossiers_programmes(ctx, r);
        dossiers.extend(dossiers_donnees(ctx, &*poste, r));
        let s = ctx.systeme();
        for pid in Self::processus_dans(ctx, &dossiers) {
            match s.arreter(pid) {
                Ok(()) => {
                    s.attendre_fin(pid, 3000);
                    ctx.journal(&format!("Retrait de {} : programme {pid} fermé", r.nom));
                }
                Err(e) => ctx.journal(&format!("Retrait de {} : programme {pid} pas fermé ({e})", r.nom)),
            }
        }
        let prog = dossier_programme(ctx, r);
        if !existe(&prog) {
            return self.finir_retrait(ctx, effets);
        }
        if est_lien(Path::new(&prog)) == Some(true) {
            if let Err(e) = std::fs::remove_dir(&prog) {
                ctx.journal(&format!("Retrait de {} : lien {prog} pas retiré ({e})", r.nom));
            }
            return self.finir_retrait(ctx, effets);
        }
        // Par la tâche SYSTEM (jamais la demande de Windows : `auto`, sans repli) ; Mindset administrateur, ou sans
        // la tâche : par Mindset lui-même (réussit si le dossier n'est pas protégé ; sinon, repris plus tard)
        if !Self::mindset_admin(ctx) && self.admin.tache_ok(ctx) {
            let p = vec![("Destination".to_string(), prog), ("Exe".to_string(), r.exe.to_string())];
            self.invoquer_admin(ctx, effets, "supprimer", p, Fin::Retrait(r.id.into()), true, None);
            return;
        }
        if let Err(e) = copies::supprimer_sans_liens(Path::new(&prog)) {
            ctx.journal(&format!("Retrait de {} : {prog} pas effacé par Mindset ({e})", r.nom));
        }
        self.finir_retrait(ctx, effets);
    }

    /// La réponse de la tâche SYSTEM pour son dossier de programme.
    pub(crate) fn retrait_programme_fini(&mut self, ctx: &Contexte, effets: &mut Effets, id: &str, ok: bool, m: &str) {
        if self.retrait.as_ref().is_none_or(|e| e.id != id) {
            return;
        }
        if !ok {
            ctx.journal(&format!("Retrait de {id} : dossier de programme pas effacé par la tâche ({m})"));
        }
        self.finir_retrait(ctx, effets);
    }

    /// Tout le reste, puis le message s'il ne reste rien ; sinon, repris au prochain lancement.
    fn finir_retrait(&mut self, ctx: &Contexte, effets: &mut Effets) {
        let Some(en_cours) = self.retrait.take() else { return };
        let Some(r) = self.retiree(&en_cours.id) else { return };
        let a = self.appli_retiree(ctx, r);
        let poste = self.poste(ctx);
        let interdits = poste.dossiers_interdits();
        let mut restes: Vec<String> = Vec::new();
        let mut effaces: Vec<String> = Vec::new();
        let prog = dossier_programme(ctx, r);
        if existe(&prog) {
            restes.push(prog.clone());
        } else {
            effaces.push(prog.clone());
        }
        // La copie non gérée que Mindset ouvrait : effacée seulement si elle est clairement à elle
        let mut copie_reglee = true;
        if let Some(d) = copie_connue(ctx, r).filter(|d| existe(d)) {
            if copie_sure(ctx, &*poste, r, &a, &d) {
                match copies::supprimer_sans_liens(Path::new(&d)) {
                    Ok(()) => {
                        ctx.journal(&format!("Retrait de {} : copie {d} effacée", r.nom));
                        effaces.push(d);
                    }
                    Err(e) => {
                        ctx.journal(&format!("Retrait de {} : copie {d} pas effacée ({e})", r.nom));
                        restes.push(d);
                        copie_reglee = false;
                    }
                }
            } else {
                ctx.journal(&format!("Retrait de {} : {d} n'est pas clairement à lui, pas touché", r.nom));
            }
        }
        // Ses données
        for d in dossiers_donnees(ctx, &*poste, r) {
            match effacer_dossier(&d, &interdits) {
                Ok(true) => {
                    if !existe(&d) {
                        effaces.push(d);
                    }
                }
                Ok(false) => {
                    ctx.journal(&format!("Retrait de {} : {d} est sous un lien ou protégé, pas touché", r.nom))
                }
                Err(e) => {
                    ctx.journal(&format!("Retrait de {} : {d} pas effacé ({e})", r.nom));
                    restes.push(d);
                }
            }
        }
        if !copies::retirer_webview(ctx, &a) {
            restes.push("son profil WebView2".into());
        }
        // Ses fichiers dans %TEMP%
        let temp = poste.temp();
        if !temp.is_empty()
            && let Ok(l) = std::fs::read_dir(&temp)
        {
            for e in l.flatten() {
                let n = e.file_name().to_string_lossy().into_owned();
                if !r.temp_dossiers.iter().any(|x| chemins::egal(x, &n)) && !r.temp_a_elle(&n) {
                    continue;
                }
                let p = e.path().to_string_lossy().into_owned();
                let dossier =
                    std::fs::symlink_metadata(&p).is_ok_and(|m| m.is_dir() || est_lien(Path::new(&p)) == Some(true));
                let res = if dossier { effacer_dossier(&p, &interdits).map(|_| ()) } else { std::fs::remove_file(&p) };
                if let Err(e) = res {
                    ctx.journal(&format!("Retrait de {} : {p} pas effacé ({e})", r.nom));
                    restes.push(p);
                }
            }
        }
        self.retirer_lancements(ctx, &*poste, r, &a, &effaces);
        // Ce que Mindset gardait sur elle
        if ctx.donnees().suite().applis.iter().any(|(i, _)| i.eq_ignore_ascii_case(r.id)) {
            ctx.donnees().ecrire_suite_appli(r.id, None);
        }
        if demarrage_appli(ctx, r.id) {
            self.mettre_demarrage(ctx, r.id, false);
        }
        if !existe(&prog) && copie_reglee && entree(ctx, r.id).is_some() {
            enregistrer(ctx, r.id, None, false);
        }
        if restes.is_empty() {
            let mut f = faites(ctx);
            f.push(r.id.to_string());
            ctx.ecrire_reglage(REGLAGE, json!(f));
            ctx.journal(&format!("{} est retiré de ce PC, avec ses fichiers. Message montré : {}", r.nom, r.message));
            effets.ajouter(signaux::bulle(&format!("{} retiré", r.nom), r.message, "info", 10000));
        } else {
            ctx.journal(&format!(
                "Retrait de {} pas fini (reste : {}) : repris au prochain lancement de Mindset",
                r.nom,
                restes.join(" ; ")
            ));
        }
        self.commencer_retraits(ctx, effets);
    }

    /// Ses valeurs « Run » et ses raccourcis qui ne lancent plus rien (ceux d'une copie restée sur le PC, que Mindset
    /// n'a pas effacée, restent).
    fn retirer_lancements(
        &mut self,
        ctx: &Contexte,
        poste: &dyn Poste,
        r: &AppliRetiree,
        a: &Appli,
        effaces: &[String],
    ) {
        let parti = |cible: &str| !existe(cible) || effaces.iter().any(|d| dans_ou_egal(cible, d));
        if let Ok(l) = poste.entrees_run() {
            for (nom, v) in l {
                let v = v.unwrap_or_default();
                let cibles: Vec<String> = [r.exe, "Mindset.exe", chemins::feuille(r.script)]
                    .iter()
                    .filter_map(|e| cible_run(&v, e))
                    .collect();
                let a_elle = r.run.iter().any(|n| chemins::egal(n, &nom)) || cible_run(&v, r.exe).is_some();
                if a_elle && cibles.iter().all(|c| parti(c)) {
                    match poste.retirer_run(&nom) {
                        Ok(()) => {
                            ctx.journal(&format!("Retrait de {} : lancement avec Windows « {nom} » retiré", r.nom))
                        }
                        Err(e) => ctx.journal(&format!("Retrait de {} : « {nom} » pas retiré ({e})", r.nom)),
                    }
                }
            }
        }
        copies::retirer_raccourci_appli(ctx, poste, a);
        let mut dossiers = effaces.to_vec();
        dossiers.push(dossier_programme(ctx, r));
        for l in poste.lieux_raccourcis() {
            let lnk = |n: &str| n.to_lowercase().ends_with(".lnk");
            for f in copies::fichiers_nommes(Path::new(&l), 2, &lnk, usize::MAX) {
                let Some(t) = poste.cible_raccourci(&f) else { continue };
                if t.is_empty() {
                    continue;
                }
                let a_elle = chemins::egal(chemins::feuille(&t), r.exe) || dossiers.iter().any(|d| dans_ou_egal(&t, d));
                if a_elle && parti(&t) {
                    match std::fs::remove_file(&f) {
                        Ok(()) => ctx.journal(&format!("Retrait de {} : raccourci {} retiré", r.nom, f.display())),
                        Err(e) => {
                            ctx.journal(&format!("Retrait de {} : raccourci {} pas retiré ({e})", r.nom, f.display()))
                        }
                    }
                }
            }
        }
    }
}
