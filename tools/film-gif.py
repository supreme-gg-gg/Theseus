#!/usr/bin/env python3
"""Make a demo GIF from the pictures a test launch took of a sheet (`--film-sheet 5`).

  tools/film-gif.py <frames dir>/sheet out.gif 3.2-5.2 5.2-17.7:7 17.7-22.8 ...

Each part is seconds of the film, from-to, and how many times faster than it ran (1 if left out). What is between the
parts is left out. Needs ffmpeg. See DEVELOPER.md, "Launch flags".
"""
import argparse, bisect, pathlib, subprocess, sys, tempfile

p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("film", type=pathlib.Path)
p.add_argument("out", type=pathlib.Path)
p.add_argument("parts", nargs="+")
p.add_argument("--fps", type=int, default=5)
p.add_argument("--width", type=int, default=800)
p.add_argument("--colors", type=int, default=80)
a = p.parse_args()

pictures = sorted(a.film.glob("*.png"))
if not pictures:
    sys.exit(f"No pictures in {a.film}")
times = [int(f.stem) / 1000 for f in pictures]
chosen = []
for part in a.parts:
    span, _, speed = part.partition(":")
    start, end = map(float, span.split("-"))
    speed = float(speed or 1)
    for i in range(round((end - start) / speed * a.fps)):
        # The latest picture taken by then.
        chosen.append(pictures[max(0, bisect.bisect_right(times, start + i * speed / a.fps) - 1)])

with tempfile.TemporaryDirectory() as tmp:
    for i, f in enumerate(chosen):
        (pathlib.Path(tmp) / f"{i:05d}.png").symlink_to(f.resolve())
    # Only the part of each picture that changed is kept, which is what makes the file small.
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", str(a.fps), "-i", f"{tmp}/%05d.png", "-vf",
                    f"format=rgb24,scale={a.width}:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors={a.colors}:reserve_transparent=1:stats_mode=full[p];"
                    "[b][p]paletteuse=dither=none:diff_mode=rectangle",
                    "-gifflags", "+offsetting-transdiff", str(a.out)], check=True)
print(f"{a.out}: {len(chosen) / a.fps:.1f} s, {a.out.stat().st_size / 1e6:.2f} MB")
