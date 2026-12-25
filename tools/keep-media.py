#!/usr/bin/env python3
"""Copy demos, screenshots and test runs to a folder that outlives this worktree.

  tools/keep-media.py                         copy everything in runs/
  tools/keep-media.py runs/import-demo ...    copy only these (files or folders, from anywhere)
      --feature NAME    the feature's folder (default: the branch name)
      --as NAME         save under another name; with one path only
      --note "TEXT"     what it shows, its PR, and whether the content is made up, public or private
      --frames          also copy the frame recorder's numbered pictures (f00001.png, ...)

The folder is "theseus-media" beside the main checkout, or $THESEUS_MEDIA. Without one, nothing is copied and it is
not an error, so the test targets can always call this. Each item goes to <folder>/<feature>/<item>/ and gets a line
in <folder>/<feature>/NOTES.md. Copies only: the originals stay, nothing in the folder is deleted, and a file is
replaced only by a newer one. It never copies .env files, a file with an API key in it, built apps or Instruments traces.
"""
import argparse, datetime, os, re, shutil, subprocess, sys

SKIP_DIRS = {".git", ".build", "DerivedData", "__pycache__"}
SKIP_DIR_ENDS = (".app", ".trace", ".dSYM")
FRAME = re.compile(r"f\d{5}\.png")
KEY = re.compile(rb"sk-ant-[A-Za-z0-9_-]{20,}")
TEXT = (".txt", ".md", ".log", ".err", ".out", ".json", ".jsonl", ".csv", ".xml", ".sh", ".py", ".swift", ".patch", "")


def git(*args):
    r = subprocess.run(["git", *args], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def media_folder():
    if os.environ.get("THESEUS_MEDIA"):
        return os.path.expanduser(os.environ["THESEUS_MEDIA"])
    common = git("rev-parse", "--path-format=absolute", "--git-common-dir")   # the main checkout's .git
    return os.path.join(os.path.dirname(os.path.dirname(common)), "theseus-media") if common else ""


def has_key(path):
    if os.path.splitext(path)[1].lower() not in TEXT:
        return False
    tail = b""
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            if KEY.search(tail + chunk):
                return True
            tail = chunk[-200:]
    return False


def files_in(item):
    """(path, path inside the item) for each file; links are left out, so nothing outside the item is picked up."""
    if os.path.isfile(item):
        yield item, os.path.basename(item)
        return
    for folder, dirs, names in os.walk(item):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS and not d.endswith(SKIP_DIR_ENDS))
        for name in sorted(names):
            path = os.path.join(folder, name)
            if not os.path.islink(path):
                yield path, os.path.relpath(path, item)


def keep(item, target, frames):
    copied = size = left_frames = 0
    for path, inside in files_in(item):
        name = os.path.basename(path)
        if name == ".DS_Store" or name.endswith(".env") or name.startswith(".env"):
            continue
        if FRAME.fullmatch(name) and not frames:
            left_frames += 1
            continue
        if has_key(path):
            print(f"  LEFT OUT, it holds an API key: {path}")
            continue
        to, now = os.path.join(target, inside), os.stat(path)
        if os.path.exists(to) and os.stat(to).st_mtime >= now.st_mtime:
            continue
        os.makedirs(os.path.dirname(to), exist_ok=True)
        shutil.copy2(path, to)
        copied, size = copied + 1, size + now.st_size
    return copied, size, left_frames


def write_note(folder, feature, name, note):
    """One line for each item. A line already there is only replaced when a new note is given."""
    path = os.path.join(folder, "NOTES.md")
    lines = open(path).read().splitlines() if os.path.exists(path) else [f"# {feature}", ""]
    start = f"- **{name}** "
    old = next((i for i, line in enumerate(lines) if line.startswith(start)), None)
    if old is not None and not note:
        return
    where = f"branch {git('branch', '--show-current') or 'none'} at {git('rev-parse', '--short', 'HEAD') or 'unknown'}"
    line = f"{start}({datetime.date.today()}, {where}): {note or 'no note yet'}"
    if old is None:
        lines.append(line)
    else:
        lines[old] = line
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("paths", nargs="*")
    p.add_argument("--feature")
    p.add_argument("--as", dest="name")
    p.add_argument("--note")
    p.add_argument("--frames", action="store_true")
    a = p.parse_args()

    media = media_folder()
    if not os.path.isdir(media):
        print(f"No media folder at {media or 'theseus-media'}, so nothing was copied. Make the folder or set THESEUS_MEDIA.")
        return
    feature = a.feature or git("branch", "--show-current") or os.path.basename(git("rev-parse", "--show-toplevel"))
    feature = re.sub(r"[/\s]+", "-", feature).strip("-.")
    items = a.paths
    if not items and os.path.isdir("runs"):
        items = [os.path.join("runs", n) for n in sorted(os.listdir("runs")) if not n.startswith(".")]
    if not items:
        print("Nothing in runs/ to keep.")
        return
    if a.name and len(items) > 1:
        sys.exit("--as takes one path")
    missing = [i for i in items if not os.path.exists(i)]
    if missing:
        sys.exit("Not found: " + ", ".join(missing))

    folder = os.path.join(media, feature)
    for item in items:
        name = a.name or os.path.basename(os.path.abspath(item))
        # A single file sits in the feature's folder itself; a folder keeps its name.
        target = folder if os.path.isfile(item) and not a.name else os.path.join(folder, name)
        copied, size, left = keep(item, target, a.frames)
        if os.path.exists(os.path.join(folder, name)):
            write_note(folder, feature, name, a.note)
        frames = f"; left out {left} recorded frames (--frames keeps them)" if left else ""
        print(f"{feature}/{name}: {copied} new files, {size / 1e6:.1f} MB{frames}")
    print(f"Saved in {folder}. Say what each item is in NOTES.md, or with --note.")


if __name__ == "__main__":
    main()
