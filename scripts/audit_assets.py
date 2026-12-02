"""Provenance and reference audit for Godot 3D models and PBR textures.

Verifies that every file under ``godot/project/assets/models/`` and
``godot/project/assets/textures/`` (excluding ``_hors-sujet-exterieur`` and
``.import`` sidecars) is registered in both ``CREDITS.md`` and ``manifest.json``
with a verifiable ``http(s)://`` URL and a permissive license (``CC0-1.0`` or
``MIT``).

With ``--check-refs``, also checks that every non-character 3D model
(``.glb`` / ``.gltf``) is referenced in ``godot/project/scripts/``.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

ALLOWED_LICENSES = frozenset({"CC0-1.0", "MIT"})
URL_PATTERN = re.compile(r"^https?://\S+$")
MODEL_EXTENSIONS = frozenset({".glb", ".gltf"})
CHARACTER_PREFIXES = (
    "models/characters/",
    "models/kenney/mini-characters/",
)


def _discover_asset_files(assets_dir: Path) -> set[str]:
    """Return sorted relative POSIX paths under models/ and textures/."""
    discovered: set[str] = set()
    for subdir_name in ("models", "textures"):
        subdir = assets_dir / subdir_name
        if not subdir.exists():
            continue
        for path in subdir.rglob("*"):
            if not path.is_file():
                continue
            rel = path.relative_to(assets_dir)
            if "_hors-sujet-exterieur" in rel.parts:
                continue
            if path.name.startswith(".") or path.suffix == ".import":
                continue
            discovered.add(rel.as_posix())
    return discovered


def _parse_manifest(manifest_path: Path) -> tuple[dict[str, dict[str, Any]], list[str]]:
    """Parse manifest.json and return per-file metadata plus structural errors."""
    errors: list[str] = []
    if not manifest_path.exists():
        return {}, [f"Missing manifest: {manifest_path}"]

    raw = json.loads(manifest_path.read_text(encoding="utf-8"))
    assets = raw.get("assets", [])
    if not isinstance(assets, list):
        return {}, ["manifest.json 'assets' field must be a list"]

    file_records: dict[str, dict[str, Any]] = {}
    assets_dir = manifest_path.parent

    for entry in assets:
        if not isinstance(entry, dict):
            errors.append("manifest.json contains non-object asset entry")
            continue
        asset_id = str(entry.get("id", "<unknown>"))
        license_name = str(entry.get("license", "")).strip()
        source_url = str(entry.get("source", "")).strip()
        author = str(entry.get("author", "")).strip()
        files = entry.get("files", [])
        if not isinstance(files, list) or not files:
            errors.append(f"manifest.json asset '{asset_id}' has no 'files' list")
            continue

        if license_name not in ALLOWED_LICENSES:
            errors.append(
                f"manifest.json asset '{asset_id}' has disallowed license '{license_name}'"
            )
        if not URL_PATTERN.match(source_url):
            errors.append(
                f"manifest.json asset '{asset_id}' has invalid source URL '{source_url}'"
            )
        if not author:
            errors.append(f"manifest.json asset '{asset_id}' is missing 'author'")

        for rel_file in files:
            rel_str = str(rel_file).strip()
            if not (assets_dir / rel_str).is_file():
                errors.append(
                    f"manifest.json asset '{asset_id}' lists missing file '{rel_str}'"
                )
            file_records[rel_str] = {
                "id": asset_id,
                "license": license_name,
                "source": source_url,
                "author": author,
            }

    return file_records, errors


def _parse_credits(credits_path: Path) -> tuple[dict[str, dict[str, str]], list[str]]:
    """Parse CREDITS.md file table rows and validate URL & license."""
    errors: list[str] = []
    if not credits_path.exists():
        return {}, [f"Missing CREDITS.md: {credits_path}"]

    file_records: dict[str, dict[str, str]] = {}
    in_files_section = False

    for line_no, raw_line in enumerate(
        credits_path.read_text(encoding="utf-8").splitlines(), start=1
    ):
        line = raw_line.strip()
        if line.startswith("## Fichiers"):
            in_files_section = True
            continue
        if not in_files_section:
            continue
        if not line.startswith("|"):
            continue

        cells = [cell.strip() for cell in line.strip("|").split("|")]
        if len(cells) < 6:
            continue
        first_cell = cells[0]
        if first_cell.startswith("---") or first_cell.startswith("Fichier"):
            continue

        rel_file = first_cell.strip("`")
        asset_id = cells[1].strip("`")
        author = cells[2]
        license_name = cells[3]
        source_url = cells[4].strip("<>")

        if license_name not in ALLOWED_LICENSES:
            errors.append(
                f"CREDITS.md:{line_no} '{rel_file}' has disallowed license '{license_name}'"
            )
        if not URL_PATTERN.match(source_url):
            errors.append(
                f"CREDITS.md:{line_no} '{rel_file}' has invalid source URL '{source_url}'"
            )
        if not author:
            errors.append(f"CREDITS.md:{line_no} '{rel_file}' is missing author")

        file_records[rel_file] = {
            "id": asset_id,
            "author": author,
            "license": license_name,
            "source": source_url,
        }

    return file_records, errors


def _check_script_references(
    discovered_files: set[str], scripts_dir: Path
) -> list[str]:
    """Verify every non-character .glb/.gltf model is referenced in Godot scripts."""
    if not scripts_dir.exists():
        return [f"Missing Godot scripts directory: {scripts_dir}"]

    corpus_parts: list[str] = []
    for gd_file in sorted(scripts_dir.rglob("*.gd")):
        corpus_parts.append(gd_file.read_text(encoding="utf-8"))
    corpus = "\n".join(corpus_parts)

    errors: list[str] = []
    for rel_file in sorted(discovered_files):
        if Path(rel_file).suffix.lower() not in MODEL_EXTENSIONS:
            continue
        if any(rel_file.startswith(prefix) for prefix in CHARACTER_PREFIXES):
            continue
        filename = Path(rel_file).name
        if rel_file not in corpus and filename not in corpus:
            errors.append(
                f"Unreferenced model in {scripts_dir}: {rel_file}"
            )
    return errors


def audit(assets_dir: Path, scripts_dir: Path, check_refs: bool = False) -> list[str]:
    """Run full provenance audit and optional Godot script reference check."""
    discovered = _discover_asset_files(assets_dir)
    manifest_records, errors = _parse_manifest(assets_dir / "manifest.json")
    credits_records, credits_errors = _parse_credits(assets_dir / "CREDITS.md")
    errors.extend(credits_errors)

    for rel_file in sorted(discovered):
        if rel_file not in manifest_records:
            errors.append(f"Not registered in manifest.json: {rel_file}")
        if rel_file not in credits_records:
            errors.append(f"Not registered in CREDITS.md: {rel_file}")

    if check_refs:
        errors.extend(_check_script_references(discovered, scripts_dir))

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Audit CC0/MIT provenance for MARÉE Godot 3D assets."
    )
    parser.add_argument(
        "--assets-dir",
        type=Path,
        default=Path("godot/project/assets"),
        help="Path to Godot assets directory (default: godot/project/assets).",
    )
    parser.add_argument(
        "--scripts-dir",
        type=Path,
        default=Path("godot/project/scripts"),
        help="Path to Godot scripts directory (default: godot/project/scripts).",
    )
    parser.add_argument(
        "--check-refs",
        action="store_true",
        help="Also verify non-character .glb/.gltf models are referenced in Godot scripts.",
    )
    args = parser.parse_args(argv)

    discovered = _discover_asset_files(args.assets_dir)
    errors = audit(args.assets_dir, args.scripts_dir, check_refs=args.check_refs)

    if errors:
        print(
            f"ASSET AUDIT FAILED ({len(errors)} issue(s) across {len(discovered)} files):",
            file=sys.stderr,
        )
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    mode = "provenance + script refs" if args.check_refs else "provenance"
    print(f"ASSET AUDIT PASSED ({mode}): {len(discovered)} files verified (100% CC0/MIT).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
