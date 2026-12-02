#!/usr/bin/env python3
"""Deterministic ZIP helpers for the Soulseek Android AAR.

The .NET Android build produces APKs, not a usable class library AAR.  The
Linux build script assembles the AAR from those APKs, runtime JARs and the
generated Java classes.  Using Python's zipfile instead of `jar`/`zip` keeps
entry order and timestamps stable across build hosts and avoids a dependency
on Info-ZIP in the F-Droid build environment.
"""

from __future__ import annotations

import argparse
import io
import os
import shutil
import sys
import zipfile

FIXED_DATE = (1980, 1, 1, 0, 0, 0)


def _zip_tree(root: str, output: str, jar_manifest: bool = False) -> int:
    root = os.path.abspath(root)
    if not os.path.isdir(root):
        raise SystemExit(f"not a directory: {root}")

    count = 0
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        if jar_manifest:
            info = zipfile.ZipInfo("META-INF/MANIFEST.MF", FIXED_DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o644 << 16
            zf.writestr(info, b"Manifest-Version: 1.0\r\n\r\n")
            count += 1
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames.sort()
            filenames.sort()
            for name in filenames:
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, root).replace(os.sep, "/")
                info = zipfile.ZipInfo(rel, FIXED_DATE)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.create_system = 3
                info.external_attr = 0o644 << 16
                with open(full, "rb") as src:
                    zf.writestr(info, src.read())
                count += 1
    return count


def _extract(
    archive: str,
    prefix: str,
    dest: str,
    suffix: str | None,
    flatten: bool,
    exclude_prefix: str | None,
) -> int:
    os.makedirs(dest, exist_ok=True)
    count = 0
    with zipfile.ZipFile(archive) as zf:
        for info in zf.infolist():
            if info.is_dir() or not info.filename.startswith(prefix):
                continue
            if suffix and not info.filename.endswith(suffix):
                continue
            if exclude_prefix and info.filename.startswith(exclude_prefix):
                continue
            rel = os.path.basename(info.filename) if flatten else info.filename
            target = os.path.join(dest, rel)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with zf.open(info) as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
            count += 1
    return count


def _check_aar(path: str, abis: list[str]) -> None:
    required = ["AndroidManifest.xml", "classes.jar"]
    for abi in abis:
        required.append(f"jni/{abi}/libmonosgen-2.0.so")
        required.append(f"jni/{abi}/libmonodroid.so")
        required.append(f"jni/{abi}/libxamarin-app.so")
        required.append(f"jni/{abi}/libassemblies.{abi}.blob.so")

    with zipfile.ZipFile(path) as zf:
        names = set(zf.namelist())
        missing = [name for name in required if name not in names]
        if missing:
            raise SystemExit("AAR is missing: " + ", ".join(missing))

        classes = zf.read("classes.jar")
    with zipfile.ZipFile(io.BytesIO(classes)) as jar:
        jar_names = set(jar.namelist())
        if "soulseek/wrapper/ISoulseekEventSink.class" not in jar_names:
            raise SystemExit("classes.jar is missing ISoulseekEventSink.class")
        r_classes = sorted(name for name in jar_names if name.startswith("soulseek/wrapper/R") and name.endswith(".class"))
        if r_classes:
            raise SystemExit("classes.jar still contains Gradle-conflicting R classes: " + ", ".join(r_classes))

    print(f"checked {path}: {len(required)} required AAR entries, ISoulseekEventSink present, no R classes")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    zip_parser = sub.add_parser("zip", help="create a deterministic ZIP from a directory")
    zip_parser.add_argument("--root", required=True)
    zip_parser.add_argument("--output", required=True)
    zip_parser.add_argument("--jar", action="store_true", help="add META-INF/MANIFEST.MF")

    extract_parser = sub.add_parser("extract", help="extract entries with a prefix")
    extract_parser.add_argument("--archive", required=True)
    extract_parser.add_argument("--prefix", default="")
    extract_parser.add_argument("--dest", required=True)
    extract_parser.add_argument("--suffix")
    extract_parser.add_argument("--flatten", action="store_true")
    extract_parser.add_argument("--exclude-prefix")

    check_parser = sub.add_parser("check-aar", help="validate the assembled AAR")
    check_parser.add_argument("--aar", required=True)
    check_parser.add_argument("--abi", action="append", required=True)

    args = parser.parse_args()
    if args.command == "zip":
        count = _zip_tree(args.root, args.output, args.jar)
        print(f"wrote {args.output} ({count} files)")
    elif args.command == "extract":
        count = _extract(
            args.archive,
            args.prefix,
            args.dest,
            args.suffix,
            args.flatten,
            args.exclude_prefix,
        )
        print(f"extracted {count} file(s) from {args.archive} to {args.dest}")
    else:
        _check_aar(args.aar, args.abi)
    return 0


if __name__ == "__main__":
    sys.exit(main())
