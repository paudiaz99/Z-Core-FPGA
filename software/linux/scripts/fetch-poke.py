#!/usr/bin/env python3
"""Check that the Pokémon Emerald checkout is present.

The engine is games/pokeemerald-sdl2pc (see .gitmodules). `make poke-rv32`
builds that tree. This no longer downloads a tarball.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    tree = ROOT / "games" / "pokeemerald-sdl2pc"
    if not (tree / ".git").is_dir():
        raise SystemExit(
            "games/pokeemerald-sdl2pc is missing. "
            "Clone the submodule listed in .gitmodules.")
    print("pokeemerald checkout", tree)


if __name__ == "__main__":
    main()
