#!/usr/bin/env python3
"""Recompute depsHash values for nix-node-build mkNodeApps entries."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PROGRAM = "update-node-apps-deps"
MISMATCH = re.compile(r"hash mismatch in fixed-output derivation '([^']+)':")
GOT = re.compile(r"got:\s*(sha256-[A-Za-z0-9+/=]+)")


def fail(message):
    print(f"{PROGRAM}: {message}", file=sys.stderr)
    sys.exit(1)


def read_targets(path):
    try:
        targets = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        fail(f"cannot read targets file {path}: {error}")
    if not isinstance(targets, dict):
        fail("targets must be a JSON object of name -> drv path")
    for name, drv in targets.items():
        if not isinstance(drv, str):
            fail(f"target {name!r} must be a drv path")
    return targets


def parse_got(name, drv, output):
    matches = [match for match in MISMATCH.finditer(output) if match.group(1) == drv]
    if len(matches) != 1:
        found = "none" if not matches else str(len(matches))
        fail(
            f"expected exactly one hash mismatch for {name} ({drv}), found {found}:\n{output}"
        )
    rest = output[matches[0].end() :]
    stop = len(rest)
    next_mismatch = MISMATCH.search(rest)
    if next_mismatch is not None:
        stop = min(stop, next_mismatch.start())
    next_error = rest.find("\nerror:")
    if next_error != -1:
        stop = min(stop, next_error)
    hashes = GOT.findall(rest[:stop])
    if len(hashes) != 1:
        found = "none" if not hashes else str(len(hashes))
        fail(
            f"expected exactly one got: hash for {name} ({drv}), found {found}:\n{output}"
        )
    return hashes[0]


def compute_hash(name, drv):
    try:
        proc = subprocess.run(
            ["nix", "build", "--no-link", f"{drv}^*"],
            capture_output=True,
            text=True,
        )
    except OSError as error:
        fail(f"cannot run nix for {name}: {error}")
    output = proc.stdout + proc.stderr
    if proc.returncode == 0:
        fail(f"expected a hash mismatch for {name} ({drv}), but the build succeeded")
    return parse_got(name, drv, output)


def compute_hashes(targets):
    hashes = {}
    by_drv = {}
    for name, drv in targets.items():
        if drv not in by_drv:
            by_drv[drv] = compute_hash(name, drv)
        hashes[name] = by_drv[drv]
    return hashes


def resolve_output(root, output):
    output_path = Path(output)
    if not output_path.is_absolute():
        root_path = Path(root)
        if not root_path.is_dir():
            fail(f"root is not a directory: {root_path}")
        output_path = root_path / output_path
    output_path = output_path.resolve()
    if output_path.is_dir():
        fail(f"output is a directory: {output_path}")
    if not output_path.parent.is_dir():
        fail(f"output directory does not exist: {output_path.parent}")
    return output_path


def write_hashes(output_path, hashes):
    payload = json.dumps(dict(sorted(hashes.items())), indent=2, ensure_ascii=False) + "\n"
    temp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            "w",
            encoding="utf-8",
            dir=output_path.parent,
            prefix=f".{output_path.name}.",
            suffix=".tmp",
            delete=False,
        ) as handle:
            temp_path = Path(handle.name)
            handle.write(payload)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temp_path, 0o644)
        os.replace(temp_path, output_path)
    except OSError as error:
        if temp_path is not None:
            temp_path.unlink(missing_ok=True)
        fail(f"cannot write {output_path}: {error}")


def main():
    global PROGRAM

    pre_parser = argparse.ArgumentParser(add_help=False)
    pre_parser.add_argument("--name", default=PROGRAM)
    pre_args, _ = pre_parser.parse_known_args()
    PROGRAM = pre_args.name

    parser = argparse.ArgumentParser(prog=PROGRAM)
    parser.add_argument("--targets", required=True, help="name -> drv path JSON")
    parser.add_argument("--root", default=".", help="base directory for --output")
    parser.add_argument("--output", help="lock file path, relative to --root")
    parser.add_argument("--name", default=PROGRAM, help="program name used in messages")
    parser.add_argument("--default-output", help=argparse.SUPPRESS)
    args = parser.parse_args()

    PROGRAM = args.name
    if args.output is None and args.default_output is None:
        fail("either --output or --default-output is required")
    output = args.output if args.output is not None else args.default_output

    targets = read_targets(args.targets)
    output_path = resolve_output(args.root, output)
    hashes = compute_hashes(targets)
    write_hashes(output_path, hashes)
    print(f"wrote {output_path} ({len(hashes)} packages)")


if __name__ == "__main__":
    main()
