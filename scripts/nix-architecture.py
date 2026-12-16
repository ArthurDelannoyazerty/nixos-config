#!/usr/bin/env python3
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # repo root containing flake.nix

# Collapse noisy leaf directories in the main tree
COLLAPSE_PREFIXES = (
    "hosts/homelab/services/media/",
    "hosts/homelab/services/monitoring/",
    "hosts/homelab/services/random/",
    "hosts/homelab/services/security/",
)

PATH_RE = re.compile(r"(?<![\w\-])(\.\.?/[\w\.\-\/]+)")

def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#.*", "", text)

def resolve_imports(nix_file: Path) -> list[Path]:
    content = strip_comments(nix_file.read_text(encoding="utf-8"))
    found = []
    for match in PATH_RE.findall(content):
        target = (nix_file.parent / match).resolve()
        if target.is_dir() and (target / "default.nix").is_file():
            target = target / "default.nix"
        elif not (target.is_file() and target.suffix == ".nix"):
            continue
        if ROOT in target.parents and target not in found and target != nix_file:
            found.append(target)
    return found

def render_tree(path: Path, prefix: str = "", seen: set[Path] | None = None, collapsed: dict[str, list[str]] | None = None) -> list[str]:
    seen = set() if seen is None else seen
    children = resolve_imports(path)
    lines = []

    # Group collapsed service folders into one summary entry per category
    items: list[tuple[str, Path | None]] = []
    seen_groups = set()
    for child in children:
        rel = child.relative_to(ROOT).as_posix()
        group = next((p for p in COLLAPSE_PREFIXES if rel.startswith(p)), None)
        if group:
            collapsed.setdefault(group, []).append(Path(rel).name)
            if group not in seen_groups:
                seen_groups.add(group)
                items.append((group, None))
        else:
            items.append((rel, child))

    for i, (label, child) in enumerate(items):
        is_last = i == len(items) - 1
        branch = "└── " if is_last else "├── "
        next_prefix = prefix + ("    " if is_last else "│   ")

        if child is None:
            count = len(collapsed[label])
            lines.append(f"{prefix}{branch}{label} ({count} services)")
        elif child in seen:
            lines.append(f"{prefix}{branch}{label} (already shown)")
        else:
            lines.append(f"{prefix}{branch}{label}")
            lines.extend(render_tree(child, next_prefix, seen | {child}, collapsed))

    return lines

def main():
    hosts = [
        ("nixos-perso", ROOT / "hosts/perso/configuration.nix"),
        ("nixos-portable", ROOT / "hosts/portable/configuration.nix"),
        ("nixos-homelab", ROOT / "hosts/homelab/configuration.nix"),
        ("devcontainer", ROOT / "hosts/devcontainer/default.nix"),
    ]

    out = ["# NixOS Architecture\n", "```text"]
    collapsed_all: dict[str, list[str]] = {}

    for name, entry in hosts:
        if not entry.exists():
            continue
        out.append(f"{name} -> {entry.relative_to(ROOT).as_posix()}")
        out.extend(render_tree(entry, "", {entry}, collapsed_all))
        out.append("")

    out.append("```")

    if collapsed_all:
        out.append("\n<details>\n<summary>Homelab services breakdown</summary>\n")
        for group, files in sorted(collapsed_all.items()):
            out.append(f"- **`{group}`** ({len(files)}): " + ", ".join(f"`{f}`" for f in sorted(files)))
        out.append("\n</details>\n")

    (ROOT / "ARCHITECTURE.md").write_text("\n".join(out), encoding="utf-8")

if __name__ == "__main__":
    main()