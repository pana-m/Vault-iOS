"""Identify the actual host on the two sign-in steps. No credentials or retries."""
from pathlib import Path
src = Path("Dependencies/SideSign/Sources/DeveloperPortal/Authentication.swift")
code = src.read_text()
needle = '        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }'
start = code.index('func sendAuthenticationRequest(')
at = code.index(needle, start) + len(needle)
assert "parameters requestParameters:" in code[start:at]
assert "Constants.URLs.grandSlamAuth" in code[start:at]
assert "X-Apple-Client-App-Name" not in code[start:at]
addition = """
        if let step = requestParameters["o"] as? String, step == "init" || step == "complete" {
            request.setValue("Vault", forHTTPHeaderField: "X-Apple-Client-App-Name")
            request.setValue("de.panam.vaultlc", forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id")
        }
"""
src.write_text(code[:at] + addition + code[at:])
