#!/usr/bin/env python3
"""Checks the pet art against its manifest, so a redrawn loop doesn't pop, clip or eat memory in the app.

    scripts/check_packs.py [PACK_FOLDER ...]      (both built-in packs by default; needs Pillow and NumPy)

Looks for: frames that are missing or differ in size, art outside its crop box (it would be cut off), folders that
take a lot of memory, transitions that don't start or end on the pose they join, acts and turns that don't start on
their pose, and frames where one picture dissolves into another.
"""
import functools
import hashlib
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

# A bit over a third of what the app keeps decoded at once (`FrameBudget`).
MEMORY_LIMIT_MB = 24
# A pose's hub: what enter: starts from and exit: ends in. The rest go through sit.
STANDING = {"idle", "walk", "run", "kick", "thirsty", "back", "wiggle", "fetch", "bath", "roam",
            "ready", "nuzzle", "pass", "trickSpin", "trickRoll", "trickFlip"}
HUBS = {"stand": "idle", "sit": "sit", "sleep": "sleep"}
EDGES = {"peekEdge": "idle", "holdEdge": "scared"}
# A transition may meet a loop with a step this much bigger than the biggest one inside it before it's a jump
# (a prop like the food bowl turning up already makes a big one).
SEAM = 1.5
# This much of a frame made of single pixels that differ from everything next to them is a dissolve, not a drawing.
SPECKLE = 0.05


@functools.lru_cache(maxsize=None)
def pixels(path):
    return np.asarray(Image.open(path).convert("RGBA")).astype(int)


def frames(pack, spec):
    paths = sorted((pack / spec["folder"]).glob("*.png"), key=lambda p: int(p.stem) if p.stem.isdigit() else 0)
    return paths[::-1] if spec.get("reversed") else paths


def difference(a, b):
    """How much of the pet changes between two frames, 0 to 1."""
    x, y = pixels(a), pixels(b)
    if x.shape != y.shape:
        return 1.0
    changed = np.abs(x - y).max(axis=2) > 24
    return changed.sum() / max(1, ((x[..., 3] > 0) | (y[..., 3] > 0)).sum())


def speckle(path):
    """How much of the pet is single source pixels (2 by 2) unlike all four neighbours, 0 to 1."""
    a = pixels(path)[::2, ::2]
    ink = a[..., 3] > 0
    c = np.pad(a[..., :3] * ink[..., None], ((1, 1), (1, 1), (0, 0)))
    middle = c[1:-1, 1:-1]
    lone = np.ones(ink.shape, bool)
    for near in (c[:-2, 1:-1], c[2:, 1:-1], c[1:-1, :-2], c[1:-1, 2:]):
        lone &= np.abs(middle - near).max(axis=2) > 40
    # With only an ear and a hoof out from behind the edge, outlines are most of the picture: that isn't a dissolve.
    return lone.sum() / max(1000, ink.sum())


def ends(name, states):
    """The states whose first frame a bridge starts and ends on."""
    kind, _, rest = name.partition(":")
    if kind == "pair":
        return rest.split(">")
    if kind in ("enter", "exit"):
        posture = states.get(rest, {}).get("posture")
        standing = posture == "stand" if posture else rest in STANDING
        hub = EDGES.get(rest) or ("idle" if standing else "sit")
        return [hub, rest] if kind == "enter" else [rest, hub]
    return [HUBS.get(s, s) for s in name.split(">")]


def look(pack, name, spec):
    """What's wrong with one folder on its own."""
    paths = frames(pack, spec)
    if not paths:
        return [f"{name}: no frames in {spec['folder']}"]
    sizes = {Image.open(p).size for p in paths}
    if len(sizes) > 1:
        return [f"{name}: frames of different sizes {sorted(sizes)}"]
    problems = []
    w, h = sizes.pop()
    x, y, cw, ch = spec.get("crop", [0, 0, w, h])
    unique = {hashlib.md5(p.read_bytes()).hexdigest(): p for p in paths}
    ink = np.zeros((h, w), bool)
    for p in unique.values():
        ink |= pixels(p)[..., 3] > 0
    ys, xs = np.nonzero(ink)
    if len(xs) and (xs.min() < x or ys.min() < y or xs.max() >= x + cw or ys.max() >= y + ch):
        problems.append(f"{name}: art at x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()} is cut off by crop {[x, y, cw, ch]}")
    mb = len(unique) * cw * ch * 4 / 1e6
    if mb > MEMORY_LIMIT_MB:
        problems.append(f"{name}: {mb:.1f} MB in memory ({len(unique)} different frames)")
    blurred = [int(p.stem) for p in unique.values() if speckle(p) > SPECKLE]
    if blurred and not spec.get("reversed"):
        problems.append(f"{name}: one picture dissolves into another in frame {', '.join(map(str, blurred))}")
    return problems


def look_act(pack, name, act, pose, both_ends):
    """An act or a turn against the pose it's from."""
    paths = frames(pack, act)
    if not paths or not pose:
        return []
    rest = frames(pack, pose)[0]
    return [f"{name}: doesn't {when} on the first frame of its pose"
            for frame, when in ((paths[0], "start"), (paths[-1], "end"))
            if (when == "start" or both_ends) and difference(frame, rest) > 0]


def look_bridge(pack, name, spec, states):
    """A transition against the poses it joins."""
    paths = frames(pack, spec)
    if not paths:
        return []
    problems = []
    biggest = max((difference(a, b) for a, b in zip(paths, paths[1:])), default=0)
    for state, frame, when in zip(ends(name, states), (paths[0], paths[-1]), ("starts", "ends")):
        if state not in states:
            continue
        gap = difference(frame, frames(pack, states[state])[0])
        if gap > SEAM * biggest:
            problems.append(f"{name}: {when} with a jump, {gap:.0%} of the first {state} frame changes "
                            f"(at most {biggest:.0%} between its own frames)")
    return problems


def check(pack, workers):
    """Hands every folder to the workers. The answer is ready when `result()` of each is."""
    manifest = json.loads((pack / "manifest.json").read_text())
    states, bridges = manifest["states"], manifest.get("bridges", {})
    acts = {f"{state} {name}": act for state, spec in states.items()
            for name, act in spec.get("life", {}).get("acts", {}).items()}
    turns = {f"turn {name}": spec for name, spec in manifest.get("turns", {}).items()}
    jobs = [workers.submit(look, pack, name, spec) for name, spec in {**states, **bridges, **acts, **turns}.items()]
    for name, act in {**acts, **turns}.items():
        pose = states.get(name.split()[1] if name in turns else name.split()[0])
        jobs.append(workers.submit(look_act, pack, name, act, pose, name in acts))
    drawn_forward = {spec["folder"] for spec in bridges.values() if not spec.get("reversed")}
    jobs += [workers.submit(look_bridge, pack, name, spec, states) for name, spec in bridges.items()
             if not (spec.get("reversed") and spec["folder"] in drawn_forward)]
    missing = []
    if "ball" in manifest and not (pack / manifest["ball"]["picture"]).is_file():
        missing.append("ball: no picture")
    for name, spec in states.items():
        missing += [f"{name}: no picture {p}" for p in spec.get("puffs", {}).get("pictures", []) if not (pack / p).is_file()]
    return jobs, missing


def main():
    packs = [Path(p) for p in sys.argv[1:]] or sorted((Path(__file__).parent.parent / "Assets/Packs").glob("*Pack"))
    bad = 0
    with ProcessPoolExecutor() as workers:
        for pack, (jobs, missing) in [(pack, check(pack, workers)) for pack in packs]:
            problems = [p for job in jobs for p in job.result()] + missing
            bad += len(problems)
            print(f"{pack.name}: " + ("fine" if not problems else f"{len(problems)} to look at"))
            for p in problems:
                print("  " + p)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
