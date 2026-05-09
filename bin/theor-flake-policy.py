#!/usr/bin/env python3
"""Check TheoR flake input pin policy."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SHARED_INPUTS = [
    "nixpkgs",
    "flake-parts",
    "treefmt-nix",
    "git-hooks-nix",
]


def fail(message: str) -> None:
    print(f"theor-flake-policy: {message}", file=sys.stderr)
    raise SystemExit(1)


def load_lock(root: Path) -> dict:
    path = root / "flake.lock"
    if not path.exists():
        fail(f"missing flake.lock: {path}")
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def input_ref(nodes: dict, node: str, name: str):
    try:
        return nodes[node]["inputs"][name]
    except KeyError:
        return None


def resolve_ref(nodes: dict, ref, start: str = "root") -> str | None:
    """Resolve a flake.lock input reference to a concrete node name.

    References are usually strings. `follows` paths are represented as lists,
    for example `["theor-project", "nixpkgs"]`.
    """
    if ref is None:
        return None
    if isinstance(ref, str):
        return ref
    if not isinstance(ref, list) or not ref:
        return None
    node = start
    for part in ref:
        node = resolve_ref(nodes, input_ref(nodes, node, part), node)
        if node is None:
            return None
    return node


def locked_identity(nodes: dict, node: str | None):
    if node is None:
        return None
    locked = nodes.get(node, {}).get("locked")
    if not locked:
        return None
    return (
        locked.get("type"),
        locked.get("owner"),
        locked.get("repo"),
        locked.get("rev"),
        locked.get("narHash"),
    )


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("root", nargs="?", default=".", help="flake root to check")
    parser.add_argument("--canonical-input", default="theor-project")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    lock = load_lock(root)
    nodes = lock.get("nodes", {})
    root_inputs = nodes.get("root", {}).get("inputs", {})

    canonical_ref = root_inputs.get(args.canonical_input)
    if canonical_ref is None:
        print("theor-flake-policy: no canonical project input; treating repository as canonical")
        return 0

    canonical_node = resolve_ref(nodes, canonical_ref)
    if canonical_node is None:
        fail(f"could not resolve canonical input {args.canonical_input!r}")

    errors: list[str] = []
    for name in SHARED_INPUTS:
        project_node = resolve_ref(nodes, root_inputs.get(name))
        canonical_dep_node = resolve_ref(nodes, input_ref(nodes, canonical_node, name), canonical_node)
        if canonical_dep_node is None:
            # The canonical flake may intentionally not provide every optional shared input.
            continue
        if project_node is None:
            if name == "nixpkgs":
                errors.append(f"root input {name!r} is missing; add `{name}.follows = \"{args.canonical_input}/{name}\"`")
            continue
        if project_node == canonical_dep_node:
            continue
        if locked_identity(nodes, project_node) == locked_identity(nodes, canonical_dep_node):
            continue
        errors.append(
            f"root input {name!r} does not follow {args.canonical_input}/{name} "
            f"({project_node} != {canonical_dep_node})"
        )

    if errors:
        for error in errors:
            print(f"theor-flake-policy: {error}", file=sys.stderr)
        return 1

    print("theor-flake-policy: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
