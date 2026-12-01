#!/usr/bin/env python3
"""Build the x64 UEFI helper and the standalone PowerShell installer."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
dist = root / "dist"
dist.mkdir(exist_ok=True)
image = dist / "omen_ac_wake.efi"

subprocess.run([
    "zig", "cc", "-target", "x86_64-windows-gnu", "-std=c17",
    "-ffreestanding", "-fno-stack-protector", "-fshort-wchar", "-mno-red-zone",
    "-Wall", "-Wextra", "-Werror", "-O2", "-nostdlib",
    "-Wl,--subsystem,efi_application", "-Wl,--entry,EfiMain",
    "firmware/omen_ac_wake.c", "-o", "dist/omen_ac_wake.efi",
], cwd=root, check=True)

files = [image, *(root / "windows" / name for name in (
    "Firmware.ps1", "Arm-AcShutdown.ps1", "Watch-Battery.ps1", "Uninstall.ps1",
))]
payload = "\n".join(f"    '{p.name}' = '{b64encode(p.read_bytes()).decode('ascii')}'" for p in files)
template = (root / "windows" / "Install.template.ps1").read_text(encoding="utf-8")
installer = dist / "Install-AcPowerReturn.ps1"
installer.write_text(template.replace("__PAYLOAD__", payload), encoding="utf-8")
(dist / "SHA256SUMS").write_text(
    "".join(f"{sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (installer, image)),
    encoding="ascii",
)
print((dist / "SHA256SUMS").read_text(), end="")
