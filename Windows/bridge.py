"""Allow the same signing identity to be saved locally on explicit request."""
from pathlib import Path
src = Path("sdk/isideload/src/sideload/sideloader.rs")
code = src.read_text()
needle = '        .context("Failed to retrieve certificate identity")?;'
assert code.count(needle) == 1
code = code.replace(needle, needle + """
        if let Some((password, output)) = self.vault_export.take() {
            let bytes = cert_identity.as_p12(&password).await?;
            use std::io::Write;
            let mut file = std::fs::OpenOptions::new().write(true).create_new(true).open(output)?;
            file.write_all(&bytes)?;
            file.sync_all()?;
        }
""")
needle = '\n    team: Option<DeveloperTeam>,'
assert code.count(needle) == 1
code = code.replace(needle, needle + '\n    pub vault_export: Option<(String, std::path::PathBuf)>,')
needle = '            team: None,'
assert code.count(needle) == 1
src.write_text(code.replace(needle,needle + '\n            vault_export: None,'))
