#!/usr/bin/env python3
"""List every copy of Theseus on this Mac, and move the stale ones to the Trash.

  tools/app-copies.py                     list only; changes nothing
  tools/app-copies.py --trash             move the stale copies to the Trash, and make macOS forget copies that are gone
  tools/app-copies.py --trash PATH...     move exactly these copies instead, e.g. ones listed as "unknown"
  tools/app-copies.py --keep NAME         never remove this copy: its path, its name or its branch (--unkeep NAME undoes it)
  tools/app-copies.py --in DIR            look only in this folder

A copy is stale when its branch is merged into origin/main or gone, or when a newer build of the same branch exists.
Never moved, whatever you ask for: a copy that is running, one you keep, one in a folder with uncommitted or unpushed
work, and one installed in a Simulator. A copy in Applications is only moved when you name its path. The tool only
moves .app bundles: it doesn't touch sessions, recordings, settings, the Keychain, branches or worktrees.
"origin/main" is as of the last `git fetch`.
"""
import argparse, datetime, glob, os, plistlib, subprocess, sys

REPO = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
HOME = os.path.expanduser("~")
LSREGISTER = ("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework"
              "/Support/lsregister")
BUNDLE_IDS = "app.theseus."          # app.theseus.mvp on the Mac, app.theseus.phone on the iPhone
KEEP = "theseus.keepApp"             # in the repo's git config, so every worktree shares it
MAIN = "origin/main"


def run(*cmd, check=True, stdin=None):
    r = subprocess.run(cmd, input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True,
                       errors="replace")
    if check and r.returncode:
        sys.exit(f"Failed: {' '.join(cmd)}\n{r.stderr.strip()}")
    return r


def git(*args, at=REPO):
    """The command's output, or None when it fails."""
    r = run("git", "-C", at, *args, check=False)
    return r.stdout.strip() if r.returncode == 0 else None


def gone(path):
    try:
        os.lstat(path)
    except (FileNotFoundError, NotADirectoryError):
        return True
    except OSError:
        pass                         # not allowed to look: assume it is there
    return False


def exists(ref):
    return git("rev-parse", "--verify", "--quiet", ref + "^{commit}")


def on_a_branch(commit):
    return bool(git("for-each-ref", "--contains", commit, "refs/heads", "refs/remotes"))


def inside(path, folder):
    return path.startswith(folder.rstrip("/") + "/")


# --- What is merged ---

class Merged:
    """Whether a commit's work is in origin/main. PRs are squashed, so ancestry isn't enough: a branch also counts
    as merged when its whole diff is the same patch as one commit on main."""

    def __init__(self):
        self.patches, self.known = None, {}

    def __call__(self, commit):
        if commit not in self.known:
            self.known[commit] = self.look(commit)
        return self.known[commit]

    def look(self, commit):
        if git("merge-base", "--is-ancestor", commit, MAIN) is not None:
            return True
        tips = git("for-each-ref", "--contains", commit, "--format=%(objectname)", "refs/heads", "refs/remotes")
        return any(self.squashed(t) for t in set((tips or "").split()))

    def squashed(self, tip):
        base = git("merge-base", MAIN, tip)
        if not base:
            return False
        if self.patches is None:
            log = run("git", "-C", REPO, "log", "-p", "--first-parent", "-n", "100", MAIN).stdout
            self.patches = {l.split()[0] for l in self.patch_ids(log)}
        mine = self.patch_ids(run("git", "-C", REPO, "diff", base, tip).stdout)
        return not mine or mine[0].split()[0] in self.patches

    @staticmethod
    def patch_ids(diff):
        return run("git", "patch-id", "--stable", stdin=diff).stdout.splitlines()


merged = Merged()


class Folder:
    """The git checkout a copy sits in, and whether it has work that exists nowhere else."""
    known = {}

    def __init__(self, top):
        self.top, self.branch = top, git("branch", "--show-current", at=top) or ""
        status = git("status", "--porcelain", at=top)
        unpushed = git("rev-list", "HEAD", "--not", "--remotes", at=top)
        self.work = None
        if status is None or unpushed is None:
            self.work = "can't read its git status"
        elif status:
            self.work = "its folder has uncommitted work"
        elif unpushed and not merged(git("rev-parse", "HEAD", at=top)):
            self.work = "its folder has unpushed commits"

    @classmethod
    def of(cls, path):
        top = git("rev-parse", "--show-toplevel", at=os.path.dirname(path))
        if not top:
            return None
        if top not in cls.known:
            cls.known[top] = cls(top)
        return cls.known[top]


# --- The copies ---

class Copy:
    def __init__(self, path, info):
        self.path, self.name = path, os.path.basename(path)[:-4]
        self.version = f"{info.get('CFBundleShortVersionString', '?')} ({info.get('CFBundleVersion', '?')})"
        self.platform = {"iphonesimulator": "simulator", "iphoneos": "iphone"}.get(info.get("DTPlatformName"), "mac")
        self.in_simulator = "/CoreSimulator/Devices/" in path
        self.installed = inside(path, "/Applications") or inside(path, HOME + "/Applications")
        self.folder = None if self.in_simulator or self.installed else Folder.of(path)
        self.changed = info.get("TheseusUncommittedChanges") in (True, "true")      # Xcode writes text
        self.branch, self.commit = info.get("TheseusBranch", ""), info.get("TheseusCommit", "")
        self.guessed = False
        exe = os.path.join(path, "" if self.platform != "mac" else "Contents/MacOS", info.get("CFBundleExecutable", ""))
        self.built = os.path.getmtime(exe if os.path.exists(exe) else path)
        if info.get("TheseusBuildDate"):          # empty when Xcode itself built an iPhone app up to 1.2.0
            stamp = datetime.datetime.strptime(info["TheseusBuildDate"], "%Y-%m-%dT%H:%M:%SZ")
            self.built = stamp.replace(tzinfo=datetime.timezone.utc).timestamp()
        elif self.folder:
            # Built before the stamp existed: take the folder's branch, and the commit it was on at that time.
            self.branch, self.guessed = self.folder.branch, True
            when = datetime.datetime.fromtimestamp(self.built).strftime("%Y-%m-%d %H:%M:%S")
            r = run("git", "-C", self.folder.top, "rev-parse", "--short=7", f"HEAD@{{{when}}}", check=False)
            if r.returncode == 0 and "only goes back" not in r.stderr:
                self.commit = r.stdout.strip()
        self.kb = int(run("du", "-sk", path, check=False).stdout.split()[0] or 0)
        self.state, self.why, self.locked = "current", "", False

    def judge(self, copies, running, keep):
        """Set state, the reason, and `locked` when nothing may move this copy."""
        def set_(state, why, locked=False):
            self.state, self.why, self.locked = state, why, locked
        if any(inside(r, self.path) for r in running):
            return set_("running", "", True)
        if self.in_simulator:
            return set_("simulator", "installed in a Simulator; delete it there", True)
        if keep & {self.path, self.name, self.branch or self.path}:
            return set_("kept", "you asked to keep it", True)
        stale = self.stale(copies)
        if self.folder and self.folder.work:
            return set_("kept", self.folder.work + (f" ({stale})" if stale else ""), True)
        if self.installed:
            behind = self.commit and git("rev-list", "--count", f"{self.commit}..{MAIN}")
            return set_("installed", f"{MAIN} has {behind} newer commits" if behind and behind != "0" else "")
        if stale:
            return set_("stale", stale)
        if not self.branch and not self.commit:
            return set_("unknown", "no record of what it was built from")

    def stale(self, copies):
        if self.branch and any(c is not self and c.platform == self.platform and c.branch == self.branch
                               and not c.in_simulator and c.built > self.built for c in copies):
            return f"a newer build of {self.branch} exists"
        if self.branch == "main":
            return None
        if not self.branch:
            return f"{self.commit} is merged" if self.commit and exists(self.commit) and merged(self.commit) else None
        tip = exists("refs/heads/" + self.branch) or exists("refs/remotes/origin/" + self.branch)
        if not tip:
            return f"branch {self.branch} is gone"
        # A build with uncommitted changes on a branch with no commits of its own holds something main doesn't.
        if not merged(tip) or (self.changed and git("merge-base", "--is-ancestor", tip, MAIN) is not None):
            return None
        # Built from a commit that another, unmerged branch has. (On no branch at all: it was amended or rebased since.)
        if self.commit and exists(self.commit) and not merged(self.commit) and on_a_branch(self.commit):
            return None
        return f"{self.branch} is merged"


def registered():
    """Paths that LaunchServices (Spotlight's Open, "Open With", `open -b`) has for Theseus."""
    paths, path, theirs = set(), None, False
    for line in run(LSREGISTER, "-dump", "Bundle").stdout.splitlines() + ["-----"]:
        if line.startswith("-----"):
            if path and theirs:
                paths.add(path)
            path, theirs = None, False
        elif line.startswith("path:"):
            path = line[5:].strip().rsplit(" (0x", 1)[0]
        elif line.startswith("identifier:"):
            theirs = line[11:].strip().startswith(BUNDLE_IDS)
    return paths


def find(registered_paths, only):
    paths = set(registered_paths)
    paths |= set(run("mdfind", f"kMDItemCFBundleIdentifier == '{BUNDLE_IDS}*'", check=False).stdout.splitlines())
    folders = ["/Applications", HOME + "/Applications", HOME + "/Downloads", HOME + "/Desktop",
               HOME + "/Library/Developer/CoreSimulator/Devices/*/data/Containers/Bundle/Application/*"]
    for line in (git("worktree", "list", "--porcelain") or "").splitlines():
        if line.startswith("worktree "):
            tree = line[9:]
            folders += [tree + "/build", tree + "/build/release", tree + "/build/*/Build/Products/*"]
    if only:
        folders = [only, only + "/*", only + "/*/*"]
    for folder in folders:
        paths |= set(glob.glob(folder + "/*.app"))
    copies = []
    for path in sorted({os.path.realpath(p) for p in paths}):
        if "/.Trash/" in path or (only and not inside(path, only)) or not os.path.isdir(path):
            continue
        for plist in ("Contents/Info.plist", "Info.plist"):
            try:
                with open(os.path.join(path, plist), "rb") as f:
                    info = plistlib.load(f)
            except (OSError, plistlib.InvalidFileException, ValueError):
                continue
            if str(info.get("CFBundleIdentifier", "")).startswith(BUNDLE_IDS):
                copies.append(Copy(path, info))
            break
    return copies


def running():
    return run("ps", "-axww", "-o", "comm=").stdout.splitlines()


def show(copies):
    rows = [("STATE", "NAME", "FOR", "VERSION", "BRANCH", "COMMIT", "BUILT", "SIZE")]
    for c in copies:
        mark = "~" if c.guessed else ""
        rows.append((c.state, c.name, c.platform, c.version, mark + c.branch if c.branch else "?",
                     (mark + c.commit if c.commit else "?") + ("+" if c.changed else ""),
                     datetime.datetime.fromtimestamp(c.built).strftime("%Y-%m-%d %H:%M"), f"{c.kb / 1024:.0f} MB"))
    widths = [max(len(r[i]) for r in rows) for i in range(len(rows[0]))]
    for i, row in enumerate(rows):
        print("  ".join(v.ljust(w) for v, w in zip(row, widths)).rstrip())
        if i:
            c = copies[i - 1]
            print("    " + c.path.replace(HOME, "~", 1) + (f"\n    {c.why}" if c.why else ""))
    print("\n~ worked out from the folder and its git history, not recorded in the app;  + built with uncommitted changes")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--trash", nargs="*", metavar="PATH")
    p.add_argument("--keep", metavar="NAME")
    p.add_argument("--unkeep", metavar="NAME")
    p.add_argument("--in", dest="only", metavar="DIR")
    a = p.parse_args()

    def named(value):            # a path is stored whole; a name or branch as typed
        return os.path.realpath(os.path.expanduser(value)) if value.endswith(".app") else value
    if a.keep:
        run("git", "-C", REPO, "config", "--local", "--add", KEEP, named(a.keep))
        return print(f"Keeping {named(a.keep)}")
    if a.unkeep:
        if git("config", "--local", "--fixed-value", "--unset-all", KEEP, named(a.unkeep)) is None:
            sys.exit(f"{named(a.unkeep)} wasn't on the keep list")
        return print(f"No longer keeping {named(a.unkeep)}")
    if not exists(MAIN):
        sys.exit(f"No {MAIN} here: run git fetch first")

    only = os.path.realpath(os.path.expanduser(a.only)) if a.only else None
    keep = set((git("config", "--local", "--get-all", KEEP) or "").splitlines())
    known = registered()
    copies = find(known, only)
    live = running()
    for c in copies:
        c.judge(copies, live, keep)
    old = sorted(q for q in known if gone(q) and (not only or inside(q, only)))
    copies.sort(key=lambda c: (c.platform != "mac", c.in_simulator, -c.built))

    if a.trash is None:
        if copies:
            show(copies)
        stale = [c for c in copies if c.state == "stale"]
        print(f"{len(copies)} copies, {len(stale)} stale ({sum(c.kb for c in stale) / 1024:.0f} MB). "
              f"macOS still lists {len(old)} that are gone.")
        if stale or old:
            print("To clean up: make apps ARGS=--trash   (moves the stale copies to the Trash)")
        return

    failed = False
    if a.trash:
        chosen = []
        for path in a.trash:
            real = os.path.realpath(os.path.expanduser(path))
            match = [c for c in copies if c.path == real]
            if not match:
                print(f"Not a copy of Theseus: {path}"); failed = True
            chosen += match
    else:
        chosen = [c for c in copies if c.state == "stale"]
    for c in chosen:
        if c.locked:
            print(f"Left alone: {c.path}\n    {c.why or c.state}"); failed = True
            continue
        if any(inside(r, c.path) for r in running()):       # opened since the list was made
            print(f"Left alone: {c.path}\n    running"); failed = True
            continue
        run("/usr/bin/trash", "-s", c.path, check=False)
        if gone(c.path):
            print(f"Moved to the Trash: {c.path}")
        else:
            print(f"Could not move: {c.path}"); failed = True
    # Look again: what was just moved is gone from its old place too.
    old = sorted(q for q in registered() if gone(q) and (not only or inside(q, only)))
    for q in old:
        run(LSREGISTER, "-u", q, check=False)
    left = len({q for q in registered() if q in old})
    if old:
        print(f"macOS forgot {len(old) - left} of {len(old)} copies that are gone.")
    if not chosen and not old:
        print("Nothing to clean up.")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
