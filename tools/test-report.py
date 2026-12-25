#!/usr/bin/env python3
"""Write one results report (REPORT.md) for one or more Theseus test runs.

    python3 tools/test-report.py <run dir> [<run dir> ...] [--out REPORT.md] [--live --speed 1.5]

A run dir is a CLI replay folder (runs/<name>) or a live-test folder (tools/live-test.sh output,
whose session is under library/). For each run the report gives the talk length, line lengths,
speakers, cards with verdict and latency, cost per hour of talk, the map, central-question
changes, call errors and the map score when score.md exists. It then checks the release targets
in TARGETS and marks each PASS, FAIL, n/a or YOUR CALL (a wrong card in a short run), and ends with the human test checklist.

Reads only local files; makes no model calls.
"""
import argparse
import json
import re
import statistics
import sys
from pathlib import Path

# Release targets. Change them here (and in DEVELOPER.md, "Testing") when the goals change.
TARGETS = {
    "cost_per_hour": 2.00,        # US$ per hour of talk, Balanced, map on
    "errors": 0,                  # failed model calls
    "live_latency_median": 45,    # s from the oldest line the look hadn't read yet to its card (live runs)
    "live_words_median": 60,      # words per transcript line (live runs)
    "question_changes_per_10min": 1,
    "easy_answer": 10,            # s to answer EASY_QUESTION, which needs no search
    "wrong_cards": 2,             # cards the judge marks wrong in a long discussion of 30 to 40; never scaled to the run
    "min_cards_for_accuracy": 30, # with fewer cards, one or two wrong ones are left to the person reading the report
    "min_minutes_for_cost": 8,    # shorter talks are dominated by fixed costs; cost is not judged
    # Performance of the Mac app in a live run (debug build, clip at 1.5x, speaker labels on), measured on
    # December 25. Processor: 12% of a core with no cards or map arriving and 14.9% in a short live run with them
    # (5 s windows up to 19%). Before the level meter stopped redrawing the whole window the same talk used 30 to
    # 36% with no cards. The limit is about one and a half times the real run.
    "live_cpu": 22,               # % of one core while the clip plays: median of 5 s windows, frame recorder taken out
    # Memory: 350 MB while listening, and up to 490 MB for some seconds each time the map redraws (graphics
    # memory). Before the speaker model was loaded for the Neural Engine only: 450 MB, and 610 with a long session.
    "live_memory": 600,           # MB, the app's highest memory footprint in the run
    "busy_mac": 50,               # % of all cores in use: above this, a processor result over the limit is YOUR CALL
}

# The general-knowledge question in samples/sample-discussion.txt. The other one there needs a search.
EASY_QUESTION = "water boil"


def read_json(p, default=None):
    try:
        return json.loads(Path(p).read_text())
    except Exception:
        return default


def read_jsonl(p):
    out = []
    try:
        for line in Path(p).read_text().splitlines():
            if line.strip():
                try:
                    out.append(json.loads(line))
                except Exception:
                    pass
    except FileNotFoundError:
        pass
    return out


def perf(run: Path):
    """Processor use and memory of the app in a live run, or None when the run has no usable log.

    The app's frame recorder writes frames/perf.csv every 5 s (FrameRecorder.measure in TheseusApp.swift): the app's
    processor time, the recorder's own share of it, the memory footprint, and the whole Mac's busy and idle ticks.
    The recorder costs more than the app does, so its share is taken out. live-test.sh notes in perf-window.json
    which frames the clip played over; without that file every line counts."""
    rows = []
    try:
        for line in (run / "frames" / "perf.csv").read_text().splitlines()[1:]:
            v = line.split(",")
            if len(v) == 7:
                rows.append([float(x) for x in v])
    except (FileNotFoundError, ValueError):
        return None
    window = read_json(run / "perf-window.json", {})
    clip = [r for r in rows if window.get("clip_from_frame", 0) <= r[0] <= window.get("clip_to_frame", float("inf"))]
    if len(clip) < 7:   # under 30 s of talk says little
        return None
    app, recorder = [], []
    for a, b in zip(clip, clip[1:]):
        secs = b[1] - a[1]
        if secs > 0:
            app.append(100 * ((b[2] - a[2]) - (b[3] - a[3])) / secs)
            recorder.append(100 * (b[3] - a[3]) / secs)
    # The tick counters are 32 bits wide and wrap after some weeks without a restart.
    busy, idle = ((clip[-1][i] - clip[0][i]) % 2 ** 32 for i in (5, 6))
    return dict(cpu=statistics.median(app), cpu_high=max(app), recorder=statistics.median(recorder),
                seconds=clip[-1][1] - clip[0][1], peak=max(r[4] for r in rows),
                busy=100 * busy / (busy + idle) if busy + idle else 0)


def session_dir(run: Path) -> Path:
    if (run / "transcript.jsonl").exists():
        return run
    for d in sorted((run / "library").glob("*/")):
        if (d / "transcript.jsonl").exists():
            return d
    sys.exit(f"No session found in {run} (expected transcript.jsonl or library/<session>/)")


def fmt_min(m):
    return f"{int(m)}:{int(round((m % 1) * 60)):02d}"


def analyse(run: Path, live: bool, speed: float):
    s = session_dir(run)
    lines = read_jsonl(s / "transcript.jsonl")
    cards = read_json(s / "cards.json", [])
    summary = read_json(s / "summary.json", {})
    mp = read_json(s / "map.json", {})
    edits = read_jsonl(s / "map-edits.jsonl")
    calls = read_jsonl(s / "calls.jsonl")
    summary_md = (run / "summary.md").read_text() if (run / "summary.md").exists() else ""

    # Talk length in minutes of original speech (a live clip played at 1.5x covers 1.5x the talk).
    minutes = float(summary.get("minutes") or 0)
    m = re.search(r"Talk replayed: (\d+):(\d+)", summary_md)
    if m:
        minutes = int(m.group(1)) + int(m.group(2)) / 60
    elif live:
        minutes *= speed

    cost = summary.get("costUSD")
    m = re.search(r"Estimated cost: \$([\d.]+)", summary_md)
    if m:
        cost = float(m.group(1))
    per_hour = cost * 60 / minutes if cost and minutes > 0 else None

    words = [len(l.get("text", "").split()) for l in lines]
    speakers = {}
    for l in lines:
        if l.get("speaker"):
            speakers[l["speaker"]] = speakers.get(l["speaker"], 0) + 1

    lat = [c["latency"] for c in cards if c.get("latency") is not None]
    errors = [c for c in calls if c.get("error.type")]
    q_changes = []
    for e in edits:
        for ch in e.get("changes", []):
            if ch.get("change") == "question" and ch.get("before"):   # setting the first question isn't a change
                q_changes.append((e.get("line"), ch.get("before"), ch.get("after")))

    # Written by tools/judge-cards.py next to the session's cards.json; None when the judge wasn't run.
    judged = read_json(s / "cards.judged.json")

    nodes = mp.get("nodes", [])
    topics = [n for n in nodes if n.get("parent") == "root" and n.get("type") == "thread"]
    score = ""
    if (run / "score.md").exists():
        t = (run / "score.md").read_text()
        i = t.find("| Measure")
        if i >= 0:
            score = t[i:].split("\n\n")[0]

    return dict(name=run.name, session=s, live=live, lines=lines, words=words, speakers=speakers,
                cards=cards, calls=calls, lat=lat, minutes=minutes, cost=cost, per_hour=per_hour, errors=errors,
                q_changes=q_changes, question=mp.get("centralQuestion") or summary.get("centralQuestion", ""),
                nodes=len(nodes), topics=[t.get("label") for t in topics], score=score, judged=judged,
                video=(run / "video.mp4").exists(), perf=perf(run) if live else None)


def checks(r):
    out = []
    def add(name, ok, detail):
        out.append((name, ok if isinstance(ok, str) else "n/a" if ok is None else ("PASS" if ok else "FAIL"), detail))
    ph = r["per_hour"]
    short = r["minutes"] < TARGETS["min_minutes_for_cost"]
    add(f"Cost at most ${TARGETS['cost_per_hour']:.2f} per hour",
        None if ph is None or short else ph <= TARGETS["cost_per_hour"],
        "no cost recorded" if ph is None else f"${ph:.2f} per hour" + (" (talk too short to judge)" if short else ""))
    add("No failed model calls", len(r["errors"]) <= TARGETS["errors"] if r["calls"] else None,
        f"{len(r['errors'])} failed" if r["calls"] else "this run has no call log")
    if r["live"]:
        med = statistics.median(r["lat"]) if r["lat"] else None
        add(f"Median card latency at most {TARGETS['live_latency_median']} s",
            None if med is None else med <= TARGETS["live_latency_median"],
            "no latency recorded" if med is None else f"{med:.0f} s over {len(r['lat'])} cards")
        wm = statistics.median(r["words"]) if r["words"] else None
        add(f"Median line at most {TARGETS['live_words_median']} words",
            None if wm is None else wm <= TARGETS["live_words_median"], f"{wm:.0f} words" if wm else "no lines")
        p = r["perf"]
        name = f"Processor use while listening at most {TARGETS['live_cpu']}% of a core"
        if p is None:
            add(name, None, "no frames/perf.csv with 30 s of talk in this run")
        else:
            over, busy = p["cpu"] > TARGETS["live_cpu"], p["busy"] > TARGETS["busy_mac"]
            add(name, "YOUR CALL" if over and busy else not over,
                f"{p['cpu']:.1f}% median over {fmt_min(p['seconds'] / 60)} of the clip, highest 5 s {p['cpu_high']:.0f}%; "
                f"the frame recorder's own {p['recorder']:.0f}% is taken out; the Mac was {p['busy']:.0f}% busy"
                + ("; that is too busy to judge, so run it again when the Mac is quieter" if over and busy else ""))
            add(f"Memory at most {TARGETS['live_memory']} MB", p["peak"] <= TARGETS["live_memory"],
                f"highest footprint {p['peak']:.0f} MB")
    allowed = max(1, r["minutes"] / 10 * TARGETS["question_changes_per_10min"])
    add("Central question stays steady", len(r["q_changes"]) <= allowed,
        f"{len(r['q_changes'])} changes in {fmt_min(r['minutes'])} of talk")
    asked = [c for c in r["cards"] if c.get("question")]
    if not any(EASY_QUESTION in c["question"] for c in asked):
        asked = []   # only the sample discussion has it
    for c in asked:
        call = next((k for k in r["calls"] if k["theseus.step"] == "ask" and k["theseus.line"] == c.get("line")), None)
        if call is None:
            continue
        secs, searches = call["gen_ai.client.inference.duration"], call["theseus.searches"]
        if EASY_QUESTION in c["question"]:
            add(f"Easy question answered in {TARGETS['easy_answer']} s, without a search",
                searches == 0 and secs <= TARGETS["easy_answer"], f"{secs:.0f} s, {searches} searches")
        else:
            add("Question about a figure is searched", searches > 0, f"{secs:.0f} s, {searches} searches")
    judged = r["judged"]
    name = f"At most {TARGETS['wrong_cards']} wrong cards (card judge)"
    if judged is None:
        add(name, None, "judge not run: python3 tools/judge-cards.py " + str(r["session"]))
    else:
        wrong = wrong_cards(r)
        ok = len(wrong) <= TARGETS["wrong_cards"]
        short = bool(ok and wrong and len(judged) < TARGETS["min_cards_for_accuracy"])
        unsure = sum(1 for j in judged if j.get("verdict") in ("unsure", "error"))
        add(name, "YOUR CALL" if short else ok,
            f"{len(wrong)} wrong of {len(judged)} judged" + (f", {unsure} unsure" if unsure else "")
            + (f"; the target is for {TARGETS['min_cards_for_accuracy']} to 40 cards, so read them below and decide" if short else ""))
    return out


def wrong_cards(r):
    return [j for j in r["judged"] or [] if j.get("verdict") == "wrong"]


def steps(r):
    """Time and cost of each step, from calls.jsonl."""
    if not r["calls"]:
        return []
    by = {}
    for c in r["calls"]:
        by.setdefault(c["theseus.step"], []).append(c)
    md = ["", "| Step | Calls | Median | Longest | Cost | An hour |", "|---|---|---|---|---|---|"]
    for step, cs in by.items():
        secs = [c["gen_ai.client.inference.duration"] for c in cs]
        cost = sum(c["theseus.cost_usd"] for c in cs)
        hour = f"${cost * 60 / r['minutes']:.2f}" if r["minutes"] else ""
        md.append(f"| {step} | {len(cs)} | {statistics.median(secs):.1f} s | {max(secs):.1f} s | ${cost:.3f} | {hour} |")
    return md


def section(r):
    md = [f"## {r['name']}{' (live)' if r['live'] else ' (replay)'}", ""]
    md.append(f"- Talk: {fmt_min(r['minutes'])} in {len(r['lines'])} lines; "
              f"words per line median {statistics.median(r['words']):.0f}, max {max(r['words'])}" if r["words"] else "- No transcript lines")
    if r["speakers"]:
        md.append("- Speakers: " + ", ".join(f"{k} {v} lines" for k, v in sorted(r["speakers"].items())))
    if r["cost"] is not None:
        md.append(f"- Cost: ${r['cost']:.2f}" + (f", about ${r['per_hour']:.2f} per hour of talk" if r["per_hour"] else ""))
    if r["lat"] and r["live"]:
        md.append(f"- Card latency: median {statistics.median(r['lat']):.0f} s, max {max(r['lat']):.0f} s")
    md.append(f"- Map: {r['nodes']} nodes, {len(r['topics'])} topics: " + "; ".join(r["topics"]))
    md.append(f"- Central question: {r['question']}" + (f" ({len(r['q_changes'])} changes)" if r["q_changes"] else ""))
    if r["errors"]:
        md.append(f"- Failed calls: {len(r['errors'])}, first: {r['errors'][0].get('error.message', '')[:160]}")
    if r["video"]:
        md.append(f"- Video: `{r['name']}/video.mp4`")
    md.append(f"- Session files: `{r['session']}`")
    md += ["", "| Check | Result | Detail |", "|---|---|---|"]
    md += [f"| {a} | {b} | {c} |" for a, b, c in checks(r)]
    if wrong_cards(r):
        md += ["", "**Cards the judge marked wrong** (it can be mistaken, so check each one):", ""]
        md += [f"- {j.get('headline')}: {j.get('reason')}" for j in wrong_cards(r)]
    md += steps(r)
    md += ["", f"Cards ({len(r['cards'])}):", ""]
    for c in r["cards"]:
        lat = f", {c['latency']:.0f} s" if c.get("latency") is not None and r["live"] else ""
        trust = "no search" if c.get("unsearched") else c.get("confidence")
        md.append(f"- [{c.get('origin')}, {c.get('verdict')}, {trust}{lat}] {c.get('headline')}")
    if r["q_changes"]:
        md += ["", "Central question changes:", ""]
        md += [f"- L{l}: “{b}” → “{a}”" for l, b, a in r["q_changes"]]
    if r["score"]:
        md += ["", "Map score:", "", r["score"]]
    return "\n".join(md)


HUMAN = """## Human test checklist

Run this only after the automated tiers pass. Two people record a real 20-30 minute conversation with
Theseus listening on the Mac's microphone (Settings > Microphones: one shared microphone).

- [ ] Before: add a short outline; check Settings > Microphones and that the level meter moves.
- [ ] During: is the map readable without touching it? Does it follow the topic you are on?
- [ ] During: are cards on time and correct? Note every card you would call wrong. One or two
  in a long discussion of 30 to 40 cards is acceptable, more blocks the release, and in a shorter one it is your call.
- [ ] During: ask one question with "Hey Theseus" and one with the hotkey. Did both answer?
- [ ] During: are Speaker 1 and Speaker 2 on the right people? Rename them in the transcript.
- [ ] After: open the recap. Does it match what you discussed? What is missing or wrong?
- [ ] After: note the three things that would most improve the next version.
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("runs", nargs="+")
    ap.add_argument("--out")
    ap.add_argument("--live", action="store_true", help="the runs are live-audio tests")
    ap.add_argument("--speed", type=float, default=1.5, help="playback speed of the live clip")
    a = ap.parse_args()
    runs = [analyse(Path(p), a.live or (Path(p) / "library").exists(), a.speed) for p in a.runs]
    all_checks = [x for r in runs for x in checks(r)]
    fails = [x for x in all_checks if x[1] == "FAIL"]
    calls = [x for x in all_checks if x[1] == "YOUR CALL"]
    result = "FAIL" if fails else "YOUR CALL" if calls else "PASS"
    out = Path(a.out) if a.out else Path(a.runs[0]) / "REPORT.md"
    md = ["# Theseus test report", "",
          f"**{result}**: {len(all_checks) - len(fails) - len(calls)} of {len(all_checks)} checks passed or n/a"
          + (" (failed: " + "; ".join(f"{f[0]} ({f[2]})" for f in fails) + ")" if fails else "")
          + (" (for you to decide: " + "; ".join(f"{c[0]} ({c[2]})" for c in calls) + ")" if calls else "") + ".", ""]
    md += [section(r) + "\n" for r in runs]
    md.append(HUMAN)
    out.write_text("\n".join(md))
    print(f"Wrote {out}: {result}")


if __name__ == "__main__":
    main()
