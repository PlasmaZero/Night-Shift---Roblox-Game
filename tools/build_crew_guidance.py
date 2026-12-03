"""Build the standalone Studio add-on from the two Rojo scripts."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "builds" / "NightShift_CrewGuidance.rbxmx"
SCRIPTS = [
    ("CrewDispatch", 1, "src/ServerScriptService/CrewDispatch.server.lua"),
    ("CrewGuidance", 2, "src/StarterPlayerScripts/CrewGuidance.client.lua"),
]


def build():
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        '<roblox version="4">',
        '  <External>null</External>',
        '  <External>nil</External>',
        '  <Item class="Folder" referent="RBX0">',
        '    <Properties><string name="Name">NightShiftCrewGuidance</string></Properties>',
    ]
    for name, context, source_path in SCRIPTS:
        source = (ROOT / source_path).read_text(encoding="utf-8").replace("]]>", "]]]]><![CDATA[>")
        lines.extend([
            f'    <Item class="Script" referent="RBX{context}">',
            '      <Properties>',
            f'        <string name="Name">{name}</string>',
            f'        <token name="RunContext">{context}</token>',
            '        <bool name="Disabled">false</bool>',
            f'        <ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>',
            '      </Properties>',
            '    </Item>',
        ])
    lines.extend(['  </Item>', '</roblox>', ''])
    return "\n".join(lines).encode("utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check the committed Studio add-on against its source.")
    args = parser.parse_args()
    data = build()
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes().replace(b"\r\n", b"\n") != data:
            raise SystemExit("Rebuild the Studio add-on with tools/build_crew_guidance.py")
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_bytes(data)
