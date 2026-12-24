#!/usr/bin/env python3
"""The signing steps of tools/ios-device.sh. It never deletes a profile and never makes a certificate.

  tools/ios-signing.py team [TEAM]            the team of this Mac's valid Apple Development certificate (or check TEAM has one)
  tools/ios-signing.py set-aside TEAM BUNDLE  move the app's saved profiles that have expired or soon will out of
                                              Xcode's folder, so that Xcode asks Apple for a new one; prints each move
  tools/ios-signing.py restore                put back the last ones set aside that haven't expired
  tools/ios-signing.py check APP TEAM BUNDLE UDID
                                              stop unless the phone will accept this build; prints when it stops opening
"""
import datetime, glob, hashlib, os, plistlib, re, subprocess, sys, tempfile

RENEW_WITHIN = datetime.timedelta(days=3)       # a free Apple account's profile lasts 7 days
XCODE = os.path.expanduser("~/Library/Developer/Xcode/UserData")
FOLDER = os.environ.get("PROFILE_FOLDER", XCODE + "/Provisioning Profiles")
ASIDE = FOLDER + " (set aside)"
LAST = ASIDE + "/last.txt"
NOW = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)     # plist dates are UTC without a zone


def run(*cmd):
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def profile(path):
    r = run("security", "cms", "-D", "-i", path)
    try:
        return plistlib.loads(r.stdout)
    except Exception:
        return None


def local(date):
    d = date.replace(tzinfo=datetime.timezone.utc).astimezone()
    return d.strftime("%A, %B %-d at %-I:%M %p")


def team(wanted=None):
    valid = set(re.findall(r"\b([0-9A-F]{40})\b", run("security", "find-identity", "-v", "-p", "codesigning").stdout.decode()))
    pems = run("security", "find-certificate", "-a", "-c", "Apple Development:", "-p").stdout.decode()
    teams = []
    for pem in re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", pems, re.S):
        der = subprocess.run(["openssl", "x509", "-outform", "DER"], input=pem.encode(), stdout=subprocess.PIPE).stdout
        if hashlib.sha1(der).hexdigest().upper() not in valid:
            continue                            # expired, or without its private key
        subject = subprocess.run(["openssl", "x509", "-noout", "-subject", "-nameopt", "multiline"], input=pem.encode(),
                                 stdout=subprocess.PIPE).stdout.decode()
        unit = re.search(r"organizationalUnitName\s*=\s*(\S+)", subject)
        if unit:
            teams.append(unit.group(1))
    if wanted and wanted not in teams:
        sys.exit(f"No valid Apple Development certificate for team {wanted} on this Mac.")
    if not teams:
        sys.exit("No valid signing certificate: open iOS/Theseus.xcodeproj in Xcode once and pick your team under "
                 "Signing & Capabilities.")
    print(wanted or teams[0])


def set_aside(team_id, bundle):
    moved = []
    for path in sorted(glob.glob(glob.escape(FOLDER) + "/*.mobileprovision")):
        p = profile(path)
        # Only ones Xcode made itself: it can't replace a profile somebody made by hand.
        if not p or not p.get("IsXcodeManaged") or p.get("Entitlements", {}).get("application-identifier") != f"{team_id}.{bundle}":
            continue
        if p["ExpirationDate"] - NOW < RENEW_WITHIN:
            os.makedirs(ASIDE, exist_ok=True)
            to = os.path.join(ASIDE, os.path.basename(path))
            os.replace(path, to)
            moved.append(to)
            print(f"The signing profile {'expired' if p['ExpirationDate'] <= NOW else 'expires'} {local(p['ExpirationDate'])}: "
                  "asking Apple for a new one.")
    if moved:
        with open(LAST, "w") as f:
            f.write("\n".join(moved))


def restore():
    if not os.path.exists(LAST):
        sys.exit(1)
    back = 0
    for path in open(LAST).read().splitlines():
        p = profile(path) if os.path.exists(path) else None
        if p and p["ExpirationDate"] > NOW:
            os.replace(path, os.path.join(FOLDER, os.path.basename(path)))
            back += 1
    sys.exit(0 if back else 1)


def check(app, team_id, bundle, udid):
    problems = []
    r = run("codesign", "--verify", "--deep", "--strict", "--verbose=2", app)
    if r.returncode:
        problems.append("the signature is broken: " + r.stderr.decode().strip().replace("\n", "; "))
    try:
        with open(app + "/Info.plist", "rb") as f:
            info = plistlib.load(f)
    except (OSError, plistlib.InvalidFileException):
        info = {}
    if info.get("CFBundleIdentifier") != bundle:
        problems.append(f"it is {info.get('CFBundleIdentifier')}, not {bundle}, so it wouldn't replace the app on the phone")
    p = profile(app + "/embedded.mobileprovision")
    if not p:
        problems.append("it has no provisioning profile")
    else:
        if p["ExpirationDate"] <= NOW:
            problems.append(f"its profile expired {local(p['ExpirationDate'])}")
        if p.get("Entitlements", {}).get("application-identifier") not in (f"{team_id}.{bundle}", f"{team_id}.*"):
            problems.append("its profile is for another app or team")
        if udid not in p.get("ProvisionedDevices", []) and not p.get("ProvisionsAllDevices"):
            problems.append("its profile doesn't include this iPhone")
        with tempfile.TemporaryDirectory() as d:
            run("codesign", "-d", f"--extract-certificates={d}/c", app)
            leaf = open(d + "/c0", "rb").read() if os.path.exists(d + "/c0") else None
        if leaf not in p.get("DeveloperCertificates", []):
            problems.append("it is signed with a certificate its profile doesn't list")
    if problems:
        sys.exit("Not installing this build:\n" + "\n".join("  - " + x for x in problems))
    print(local(p["ExpirationDate"]))


if __name__ == "__main__":
    commands = {"team": team, "set-aside": set_aside, "restore": restore, "check": check}
    if len(sys.argv) < 2 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    commands[sys.argv[1]](*sys.argv[2:])
