#!/usr/bin/env python3
"""tokens_to_swift.py — generate AutopalTokens.swift from docs/design/tokens.json.

Autopal design system single-source-of-truth generator (ARCHITECTURE §6.3,
AGENTS.md rule 9). Emits standard SwiftUI Color accessors that adapt to
light and dark appearances without importing UIKit directly into the core.

Usage:
    python3 scripts/tokens_to_swift.py           # rewrite in place
    python3 scripts/tokens_to_swift.py --check   # exit 1 if out of sync
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "docs" / "design" / "tokens.json"
APP_DST = ROOT / "autopal-obd-ios" / "Theme" / "AutopalTokens.swift"
WIDGET_DST = ROOT / "AutopalWidgets" / "AutopalTokens.swift"

HEX_RE = re.compile(r"^#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$")


def camel(name):
    parts = name.split("-")
    return parts[0] + "".join(p.capitalize() for p in parts[1:])


def resolve(by_name, value, theme, depth=0):
    if depth > 10:
        sys.exit(f"tokens.json: cyclic alias in colour '{value}'")
    if isinstance(value, dict):
        value = value[theme]
    m = re.fullmatch(r"\{([a-zA-Z0-9-]+)\}", value)
    if m:
        target = m.group(1)
        if target not in by_name:
            sys.exit(f"tokens.json: unknown colour alias '{{{target}}}'")
        return resolve(by_name, by_name[target]["value"], theme, depth + 1)
    return value


def hex_parts(value, name):
    m = HEX_RE.match(value)
    if not m:
        sys.exit(f"tokens.json: colour '{name}' has unsupported value '{value}' (use #rrggbb or #rrggbbaa)")
    alpha = int(m.group(2), 16) / 255 if m.group(2) else 1.0
    return f"0x{m.group(1).upper()}", f"{alpha:.3f}".rstrip("0").rstrip(".") if alpha < 1 else "1"


def px(value, name):
    m = re.fullmatch(r"(\d+(?:\.\d+)?)px", value)
    if not m:
        sys.exit(f"tokens.json: '{name}' must be in px, got '{value}'")
    return m.group(1)


def generate():
    data = json.loads(SRC.read_text(encoding="utf-8"))
    themes = [t["id"] for t in data["color"]["themes"]]
    if "light" not in themes or "dark" not in themes:
        sys.exit("tokens.json: expected themes 'light' and 'dark'")
    colors = data["color"]["tokens"]
    by_name = {t["name"]: t for t in colors}
    out = [
        "// GENERATED from docs/design/tokens.json by scripts/tokens_to_swift.py. Do not edit by hand.",
        f"// Design system: {data.get('name', 'Autopal')} v{data.get('version', 1)}.",
        "import SwiftUI",
        "#if canImport(UIKit)",
        "import UIKit",
        "#endif",
        "",
        "public enum AutopalTokens {",
    ]
    for t in colors:
        lh, la = hex_parts(resolve(by_name, t["value"], "light"), t["name"])
        dh, da = hex_parts(resolve(by_name, t["value"], "dark"), t["name"])
        out.append(f"    /// {t.get('usage', '')}")
        out.append(f"    public static let {camel(t['name'])} = Color(light: {lh}, lightAlpha: {la}, dark: {dh}, darkAlpha: {da})")
    out.append("")
    for cat in ("spacing", "radius", "elevation"):
        if cat in data:
            out.append(f"    // MARK: - {cat.capitalize()}")
            for t in data[cat]["tokens"]:
                out.append(f"    /// {t.get('usage', '')}")
                out.append(f"    public static let {camel(t['name'])}: CGFloat = {px(t['value'], t['name'])}")
            out.append("")

    # Conveniences matching design conventions
    out.append("    // MARK: - Spacing & Radius Enums")
    out.append("    public enum Spacing {")
    out.append("        public static let s1: CGFloat = 4")
    out.append("        public static let s2: CGFloat = 8")
    out.append("        public static let s3: CGFloat = 12")
    out.append("        public static let s4: CGFloat = 16")
    out.append("        public static let s6: CGFloat = 24")
    out.append("        public static let s8: CGFloat = 32")
    out.append("    }")
    out.append("")
    out.append("    public enum Radius {")
    out.append("        public static let sm: CGFloat = 12")
    out.append("        public static let md: CGFloat = 16")
    out.append("        public static let lg: CGFloat = 20")
    out.append("        public static let full: CGFloat = 9999")
    out.append("    }")
    out.append("")
    out.append("}")
    out.append("")
    out.append("""\
private extension Color {
    init(light: UInt32, lightAlpha: Double, dark: UInt32, darkAlpha: Double) {
        #if canImport(UIKit)
        // @Sendable + nonisolated helper: UIKit resolves this on SwiftUI's render thread, and the
        // app target defaults to MainActor isolation, which would trap in dispatch_assert_queue.
        self.init(uiColor: UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(rgb: dark, alpha: darkAlpha)
                : UIColor(rgb: light, alpha: lightAlpha)
        })
        #else
        self.init(rgb: dark, alpha: darkAlpha)
        #endif
    }

    init(rgb: UInt32, alpha: Double) {
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

#if canImport(UIKit)
private extension UIColor {
    nonisolated convenience init(rgb: UInt32, alpha: Double) {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: CGFloat(alpha))
    }
}
#endif
""")
    return "\n".join(out)


def main():
    check_mode = "--check" in sys.argv
    text = generate()
    dests = [APP_DST, WIDGET_DST]
    for dst in dests:
        if not dst.exists():
            continue
        current = dst.read_text(encoding="utf-8")
        if check_mode:
            if current != text:
                sys.exit(f"error: {dst.relative_to(ROOT)} is out of date. Run python3 scripts/tokens_to_swift.py")
        else:
            if current != text:
                dst.write_text(text, encoding="utf-8")
                print(f"wrote {dst.relative_to(ROOT)}")
    if check_mode:
        print("OK: AutopalTokens.swift matches tokens.json")


if __name__ == "__main__":
    main()
