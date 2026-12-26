"""Use the published combo's embedded store and intents, with the locally built SideStore executable."""
import hashlib, os
import plistlib
from pathlib import Path
import sys
import zipfile

PIN = "878c16c6a140a5c5515d8af24648f65707b3ba780d2da40c2de6641814f00514"
BASE = "Payload/LiveContainer.app/"
STORE = "Frameworks/SideStoreApp.framework/"
HOST_ID = "de.panam.vaultlc"

def package(source, app, output):
    if hashlib.sha256(source.read_bytes()).hexdigest() != PIN:
        raise ValueError("Upstream combo changed. Review it before updating the pin.")
    with zipfile.ZipFile(source) as combo:
        original = plistlib.loads(combo.read(BASE+"Info.plist"))
        host = plistlib.loads((app/"Info.plist").read_bytes())
        assert host["CFBundleIdentifier"] == HOST_ID
        assert original["CFBundleIdentifier"] == "com.kdt.livecontainer"
        assert "8db9124" in original["LCVersionInfo"]
        assert host["CFBundleShortVersionString"] == original["CFBundleShortVersionString"]
        version = plistlib.loads(combo.read(BASE+STORE+"Info.plist"))["CFBundleShortVersionString"]
        assert version == "0.7.0-20261206.542+6c257acf", version
        for key in ("ALTAppGroups","INIntentsSupported","NSUserActivityTypes"):
            host[key] = original[key]
        host["CFBundleURLTypes"].append({
            "CFBundleURLName": HOST_ID+".sidestorebackupurlscheme",
            "CFBundleURLSchemes": ["sidestore-"+HOST_ID]})
        binary = (Path(os.environ["RUNNER_TEMP"])/"Store66").read_bytes()
        assert b"X-Apple-Client-App-Name" in binary and b"X-Apple-I-Client-Bundle-Id" in binary
        host["VaultSSHash"] = hashlib.sha256(binary).hexdigest()
        host["VaultStoreVariant"] = "6.6"
        host["VaultComboSHA256"] = PIN
        (app/"Info.plist").write_bytes(plistlib.dumps(host, fmt=plistlib.FMT_BINARY))
        files = {}
        for item in combo.infolist():
            if item.is_dir() or not item.filename.startswith(BASE):
                continue
            path = item.filename[len(BASE):]
            if not (path.startswith((STORE,"Metadata.appintents/")) or path in
                    ("Settings.bundle/Root.plist","Intents.intentdefinition","ViewApp.intentdefinition")):
                continue
            if ".." in Path(path).parts or path in files:
                raise ValueError(path)
            data = binary if path == STORE+"SideStore" else combo.read(item)
            files[path] = hashlib.sha256(data).digest()
            target = app/path
            target.parent.mkdir(parents=True,exist_ok=True)
            target.write_bytes(data)
            if item.external_attr >> 16 & 0o111 or path == STORE+"SideStore":
                target.chmod(0o755)
        assert STORE+"SideStore" in files and STORE+"LCAppInfo.plist" in files
        assert "Metadata.appintents/extract.actionsdata" in files
        assert "Settings.bundle/Root.plist" in files
    with zipfile.ZipFile(output,"w",compression=zipfile.ZIP_DEFLATED) as out:
        for path in sorted(app.rglob("*")):
            out.write(path, BASE+path.relative_to(app).as_posix())
    with zipfile.ZipFile(output) as out:
        for name,digest in files.items():
            assert hashlib.sha256(out.read(BASE+name)).digest() == digest, name
        print("Verified",len(files),"packaged files, SideStore SHA256",files[STORE+"SideStore"].hex())

if __name__ == "__main__":
    package(*map(Path,sys.argv[1:]))
