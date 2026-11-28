//! Les applis retirées de la suite sur PC (Mindset 3.1.1) : la description de chacune, écrite ici, dans Mindset.
//!
//! Elle n'est pas dans apps.json : la liste en ligne est lue aussi par les anciens Mindset, et l'entrée d'une appli
//! retirée en est supprimée. Ce que Mindset en fait :
//! - le bloc « liste » ne la montre plus, même si une liste (gardée, en ligne) la donne encore : ni carte, ni onglet,
//!   ni recherche de version ;
//! - le bloc « installations » la retire du PC au lancement, toute seule, avec tous ses fichiers, puis le dit une
//!   seule fois (`mindset_installations::retrait`).
//!
//! Retirer une autre appli plus tard : une entrée de plus dans [`RETIREES`], reprise de son entrée de apps.json.

use crate::appli::Appli;

/// Une appli retirée : ce que Mindset doit savoir pour la retirer d'un PC. Rien ici ne vient d'un fichier lu sur le
/// disque : tous les chemins sont construits depuis les dossiers connus (programmes, données de la suite,
/// %LOCALAPPDATA%, %TEMP%) et ces noms.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AppliRetiree {
    /// L'id de la liste (« evermind »)
    pub id: &'static str,
    /// Son nom, aussi celui de son dossier de programme et de ses dossiers de données (« Evermind »)
    pub nom: &'static str,
    pub couleur: &'static str,
    pub depot: &'static str,
    pub zip: &'static str,
    pub dossier_zip: &'static str,
    /// Son programme (« Evermind.exe »)
    pub exe: &'static str,
    /// Son script principal (« fichiers\Evermind.ps1 »)
    pub script: &'static str,
    /// Son verrou quand elle tourne (« Local\Evermind-Instance »)
    pub mutex: &'static str,
    pub afficher_signal: &'static str,
    /// Ses dossiers de données sous %LOCALAPPDATA% (le premier est son ancien dossier, celui de apps.json)
    pub donnees_locales: &'static [&'static str],
    /// Les noms de ses valeurs « lancer avec Windows » (HKCU\Software\Microsoft\Windows\CurrentVersion\Run)
    pub run: &'static [&'static str],
    /// Ses dossiers dans %TEMP%
    pub temp_dossiers: &'static [&'static str],
    /// Le début du nom de ses fichiers temporaires (sans tenir compte des majuscules), suivi d'un chiffre (son numéro
    /// de processus) ou de l'un de [`AppliRetiree::temp_suites`]
    pub temp_debut: &'static str,
    pub temp_suites: &'static [&'static str],
    /// Ce qu'une copie de l'appli contient à sa racine (zip publié, et ce que sa mise à jour y laisse) : une copie non
    /// gérée par Mindset n'est effacée que si elle ne contient rien d'autre
    pub racine_copie: &'static [&'static str],
    /// Le message montré une fois, quand elle est retirée
    pub message: &'static str,
}

/// Les applis retirées.
pub const RETIREES: &[AppliRetiree] = &[AppliRetiree {
    // (repris de l'entrée de Mindset\fichiers\apps.json de Mindset 3.1.0 ; Evermind\fichiers\modules : donnees.ps1:7-35,
    // systeme.ps1:7-8, maj.ps1:12, voix.ps1, eveil.ps1, themes.ps1:138)
    id: "evermind",
    nom: "Evermind",
    couleur: "#B04BFF",
    depot: "JordanJacquot/Evermind",
    zip: "Evermind.zip",
    dossier_zip: "Evermind",
    exe: "Evermind.exe",
    script: r"fichiers\Evermind.ps1",
    mutex: r"Local\Evermind-Instance",
    afficher_signal: r"Local\Evermind-Afficher",
    donnees_locales: &["Evermind", r"Mindset\Evermind"],
    run: &["Evermind"],
    temp_dossiers: &["Evermind-maj"],
    temp_debut: "evermind-",
    temp_suites: &["pack-"],
    racine_copie: &[
        "Evermind.exe",
        "Mindset.exe",
        "LISEZMOI.txt",
        "version.json",
        "fichiers",
        "fichiers.ancien",
        "racine.ancien",
    ],
    message: "Evermind ne fait plus partie de Mindset sur PC. Il a été retiré de ton PC, avec ses fichiers.",
}];

/// L'appli retirée qui a cet id (sans tenir compte des majuscules).
pub fn retiree(id: &str) -> Option<&'static AppliRetiree> {
    RETIREES.iter().find(|r| r.id.eq_ignore_ascii_case(id))
}

/// Cet id est-il celui d'une appli retirée ?
pub fn est_retiree(id: &str) -> bool {
    retiree(id).is_some()
}

impl AppliRetiree {
    /// L'appli telle que les règles de Mindset s'en servent. `localappdata` : %LOCALAPPDATA% (vide : inconnu, son
    /// ancien dossier de données reste vide).
    pub fn appli(&self, localappdata: &str) -> Appli {
        let donnees = match self.donnees_locales.first() {
            Some(d) if !localappdata.is_empty() => format!(r"{}\{d}", localappdata.trim_end_matches('\\')),
            _ => String::new(),
        };
        Appli {
            id: self.id.into(),
            genre: "powershell".into(),
            nom: self.nom.into(),
            couleur: self.couleur.into(),
            app_id: format!("JordanJacquot.{}", self.nom),
            depot: self.depot.into(),
            zip: self.zip.into(),
            dossier_zip: self.dossier_zip.into(),
            exe: self.exe.into(),
            script: self.script.into(),
            mutex: self.mutex.into(),
            afficher_signal: self.afficher_signal.into(),
            donnees,
            ..Default::default()
        }
    }

    /// Ce nom de fichier ou de dossier de %TEMP% est-il à elle ?
    pub fn temp_a_elle(&self, nom: &str) -> bool {
        let Some(reste) = suite_commun::chemins::apres_debut(nom, self.temp_debut) else { return false };
        reste.chars().next().is_some_and(|c| c.is_ascii_digit())
            || self
                .temp_suites
                .iter()
                .any(|s| suite_commun::chemins::apres_debut(reste, s).is_some_and(|x| !x.is_empty()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn evermind_est_retiree() {
        let r = retiree("Evermind").unwrap();
        assert!(est_retiree("evermind") && !est_retiree("nevermind") && !est_retiree(""));
        let a = r.appli(r"C:\Users\x\AppData\Local\");
        assert_eq!(a.donnees, r"C:\Users\x\AppData\Local\Evermind");
        assert_eq!(a.exe, "Evermind.exe");
        assert_eq!(a.mutex, r"Local\Evermind-Instance");
        assert_eq!(a.app_id, "JordanJacquot.Evermind");
        assert_eq!(r.appli("").donnees, "");
        assert!(!r.message.contains('\u{2014}') && !r.message.contains('\u{2013}'));
    }

    #[test]
    fn fichiers_temporaires_a_elle() {
        let r = retiree("evermind").unwrap();
        for n in ["evermind-1234.wav", "evermind-77-texte", "Evermind-5-eveil.wav", "evermind-pack-1a2b3c4d"] {
            assert!(r.temp_a_elle(n), "{n}");
        }
        for n in
            ["evermind-", "evermind-pack-", "evermind-abc", "evermindx-1", "Evermind-maj", "autre-1.wav", "nevermind-1"]
        {
            assert!(!r.temp_a_elle(n), "{n}");
        }
    }

    #[test]
    fn ids_uniques() {
        let mut vus = std::collections::HashSet::new();
        assert!(RETIREES.iter().all(|r| vus.insert(r.id.to_ascii_lowercase())));
    }
}
