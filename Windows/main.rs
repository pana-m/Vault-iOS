use idevice::usbmuxd::{UsbmuxdAddr, UsbmuxdConnection};
use isideload::{
    anisette::remote_v3::RemoteV3AnisetteProvider,
    auth::apple_account::{AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse},
    dev::{
        certificates::DevelopmentCertificate, developer_session::DeveloperSession,
        teams::DeveloperTeam,
    },
    sideload::{SideloaderBuilder, TeamSelection, builder::MaxCertsBehavior},
    util::{callbacks::ExtensionsBehaviorCallbackBox, keyring_storage::KeyringStorage},
};
use std::{env, path::PathBuf};


fn ask(prompt: &str) -> String {
    println!("{prompt}");
    let mut line = String::new();
    std::io::stdin().read_line(&mut line).expect("Eingabe nicht verfügbar");
    line.trim().to_owned()
}

#[tokio::main]
async fn main() {
    std::panic::set_hook(Box::new(|_| eprintln!("Unerwarteter Fehler. Abgebrochen.")));
    let success = install().await;
    ask("Zum Schließen Enter drücken.");
    if !success { std::process::exit(1); }
}

async fn install() -> bool {
    println!("Vault USB 7 | Signieren und installieren");
    let app_path = match env::args_os().nth(1) {
        Some(file) => PathBuf::from(file),
        None => PathBuf::from(ask("IPA-Datei hier hineinziehen und Enter drücken.").trim_matches('"')),
    };
    if !app_path.is_file() || !app_path.to_string_lossy().to_lowercase().ends_with(".ipa") {
        println!("Keine IPA-Datei gefunden."); return false
    }
    let _ = rustls::crypto::ring::default_provider().install_default();
    if isideload::init().is_err() {return false}
    let Ok(mut mux) = UsbmuxdConnection::default().await else {
        println!("Apple-Geräte unter Windows installieren und iPhone per USB verbinden."); return false
    };
    let Ok(devices) = mux.get_devices().await else {println!("USB-Abfrage fehlgeschlagen."); return false};
    if devices.len() != 1 { println!("Genau ein entsperrtes iPhone anschließen und Vertrauen bestätigen."); return false }
    let Ok(addr) = UsbmuxdAddr::from_env_var() else { return false };
    let provider = devices[0].to_provider(addr,"Vault USB");
    println!("Datei {}. Nur eigene oder vertrauenswürdige Apps installieren. Bestehende Apps mit gleicher Kennung können ersetzt werden.",app_path.display());
    println!("Anmeldung bei Apple über isideload mit Anisette-Dienst ani.iloader.app. Signierdaten werden im Windows-Anmeldedatenspeicher gesichert.");
    if ask("Zur Bestätigung JA eingeben.") != "JA" {return false}
    let id = ask("Apple Account");
    let apple_id = &id;
    let Ok(password) = rpassword::prompt_password("Apple-Passwort (verdeckt) ") else {return false};
    let Ok(anisette) = RemoteV3AnisetteProvider::default_provider() else {return false};
    let get_2fa_code = async |_: TwoFactorCallbackParams| {
        let code = rpassword::prompt_password("Apple-Bestätigungscode ").unwrap_or_default();
        Ok(TwoFactorCallbackResponse::SubmitCode(code.trim().to_string()))
    };
    let result = AppleAccount::builder(apple_id).anisette_provider(anisette)
        .login(&password, get_2fa_code).await;
    drop(password);
    let mut account = match result {
        Ok(a) => a,
        Err(e) => {
            let msg = format!("{e:?}");
            let code = ["-29004","-45061","-45063","-20970","503"].into_iter().find(|c| msg.contains(*c)).unwrap_or("unbekannt");
            println!("Anmeldung fehlgeschlagen ({code}). Installation nicht gestartet."); return false
        }
    };
    let Ok(dev_session) = DeveloperSession::from_account(&mut account).await else {println!("Apple-Entwicklerzugang prüfen."); return false};
    let team_selection_prompt = |teams: &Vec<DeveloperTeam>| {
        println!("Please select a team:");
        for (index, team) in teams.iter().enumerate() {
            println!(
                "{}: {} ({})",
                index + 1,
                team.name.as_deref().unwrap_or("<Unnamed>"),
                team.team_id
            );
        }
        let mut input = String::new();
        std::io::stdin().read_line(&mut input).unwrap();
        let selection = input.trim().parse::<usize>().ok()?;
        if selection == 0 || selection > teams.len() {
            return None;
        }
        Some(teams[selection - 1].team_id.clone())
    };


    let cert_selection_prompt = async |_: Vec<DevelopmentCertificate>| {
        println!("Zertifikatslimit erreicht. Keine Zertifikate widerrufen.");
        Ok(None)
    };
    let mut sideloader = SideloaderBuilder::<_, ExtensionsBehaviorCallbackBox>::new(
        dev_session,
        apple_id.to_string(),
    )
    .team_selection(TeamSelection::PromptOnce(team_selection_prompt))
    .max_certs_behavior(MaxCertsBehavior::Prompt(cert_selection_prompt))
    .storage(Box::new(KeyringStorage::new("VaultUSB".to_string())))
    .machine_name("VaultUSB".to_string())
    .build();

    if ask("Optional für Gast-Apps. Eigenes Signierzertifikat samt privatem Schlüssel lokal speichern? Mit P12 bestätigen oder mit Enter überspringen.") == "P12" {
        let path = PathBuf::from(ask("Vollständiger Pfad für eine neue .p12-Datei in einem privaten lokalen Ordner"));
        if !path.is_absolute() || path.extension().and_then(|v|v.to_str()) != Some("p12") || path.exists() || path.to_string_lossy().starts_with(r"\\") {
            println!("Ungültiger Pfad oder Datei existiert bereits."); return false
        }
        let Ok(pass) = rpassword::prompt_password("Neues eigenes Zertifikatspasswort (mindestens 16 Zeichen, kein Apple-Passwort) ") else {return false};
        if pass.chars().count()<16 || rpassword::prompt_password("Wiederholen ").ok().as_ref()!=Some(&pass) {println!("Passwörter prüfen.");return false}
        println!("Die Datei entsteht vor der Installation. Nur privat übertragen und niemals weitergeben.");
        sideloader.vault_export = Some((pass, path));
    }
    let result = sideloader
        .install_app(
            &provider,
            app_path,
            None::<fn(f32) -> std::future::Ready<()>>,
            None,
        )
        .await;

    if result.is_ok() {println!("Installation abgeschlossen.");true}
    else {println!("Installation fehlgeschlagen. Prüfe Gerätevertrauen, freie App-IDs, Zertifikat und Profil.");false}
}
