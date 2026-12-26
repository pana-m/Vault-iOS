import sys, plistlib, zipfile, json
from pathlib import PurePosixPath
for name in sys.argv[1:]:
    with zipfile.ZipFile(name) as archive:
        assert archive.testzip() is None
        assert all('..' not in PurePosixPath(path).parts and not path.startswith('/') for path in archive.namelist())
        base = "Payload/LiveContainer.app/"
        info=plistlib.loads(archive.read(base+"Info.plist"))
        assert info["CFBundleIdentifier"] == "de.panam.vaultlc", info["CFBundleIdentifier"]
        assert info["CFBundleDisplayName"]=="Vault"
        assert "vaultlc" in info["CFBundleURLTypes"][0]["CFBundleURLSchemes"]
        assert "sidestore" not in [s for item in info["CFBundleURLTypes"] for s in item["CFBundleURLSchemes"]]
        assert "sidestore" in info["LSApplicationQueriesSchemes"]
        assert len(json.loads(archive.read(base+"sources.json")))>=5
        for exe in (info['CFBundleExecutable'],'Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI'):
            blob=archive.read(base+exe)
            assert blob[:4] in (bytes.fromhex("cffaedfe"),bytes.fromhex("cafebabe"))
            if 'SwiftUI' in exe: assert b'VaultStore' in blob
        w=base+'PlugIns/VaultWidget.appex/'
        assert (w+'Info.plist' in archive.namelist()) == ('-Widget' in name)
        if '-Widget' in name:
            widget=plistlib.loads(archive.read(w+'Info.plist'))
            assert widget['CFBundleIdentifier'].startswith(info['CFBundleIdentifier']+'.')
            assert widget['NSExtension']['NSExtensionPointIdentifier']=='com.apple.widgetkit-extension'
            assert len(archive.read(w+widget['CFBundleExecutable']))>10000
        print(name,info['CFBundleIdentifier'],len(archive.namelist()),'OK')
        if '-SideStore' in name:
            assert info["VaultStoreVariant"] == "6.6"
            binary=archive.read(base+"Frameworks/SideStoreApp.framework/SideStore")
            assert all(key in binary for key in (b"X-Apple-Client-App-Name",b"X-Apple-I-Client-Bundle-Id",b"de.panam.vaultlc"))
            assert info["VaultComboSHA256"] == "878c16c6a140a5c5515d8af24648f65707b3ba780d2da40c2de6641814f00514"
            assert (archive.getinfo(base+"Frameworks/SideStoreApp.framework/SideStore").external_attr >> 16) & 0o111
            assert "sidestore-de.panam.vaultlc" in info["CFBundleURLTypes"][1]["CFBundleURLSchemes"]
            assert len(archive.read(base+"Frameworks/SideStoreApp.framework/SideStore"))>10000
            assert base+"Frameworks/SideStoreSupport.framework/SideStoreSupport" in archive.namelist()
            assert b"RefreshAllAppsIntent" in archive.read(base+"Metadata.appintents/extract.actionsdata")
            assert 'RefreshAllIntent' in info['INIntentsSupported']
