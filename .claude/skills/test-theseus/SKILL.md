---
name: test-theseus
description: Test a Theseus version, Mac app, iPhone app or both, end to end and write one results report. Use after a batch of changes, before opening or merging a version PR, or when asked to "test", "verify" or "benchmark" Theseus. Runs the replay, live and iPhone tiers from DEVELOPER.md ("Testing"), checks the release targets, looks at the recording or screenshots, judges the cards, and ends with the human (and on-phone) test checklist.
---

# Test Theseus

The tiers, targets and setup are in `DEVELOPER.md`, section "Testing". This skill is the procedure.
Both apps run the same engine (`Sources/TheseusCore`), so the Mac tiers cover most of the iPhone too; the
iPhone tiers (1b, 2p, 4p) add its screens, its short-chat settings and what only a real phone can show.
Work from the repo root. Every tier calls the Claude API and costs money.

## 0. Decide what to run

Pick the tiers from the request:

| Request | Run |
|---|---|
| Any change, first | Tier 0 (`make test`, free and offline) |
| A quick check after a change, or nothing said | Tier 1 (`make test-replay`), then tier 2 (`make test-live`) |
| A map or prompt change worth benchmarking | Tier 1 with `FULL=1` (~45 min, ~$5): ask first |
| A release candidate | Tiers 1 (`FULL=1`), 2 and 3 (`make test-live-long`, ~42 min, ~$1.50), then the card judge on every run and `make test-report` again: ask first |
| Only the live path (audio, UI, speakers) | Tier 2 |
| A change to the iPhone app's screens | Tier 1b (`make test-ios`): look at the screenshots in `runs/test-ios-<stamp>/` |
| A change to the engine, or to the short-chat profile | Tier 1, tier 1b, then tier 2p (`make test-live-phone`) |
| A change to card prompts or the card model | Replay the four Hard Fork clips (`samples/external/hf/*.txt`) with `--profile short`, then `tools/judge-cards.py` on the runs (~$4): ask first |
| An iPhone release candidate | Tiers 1, 1b, 2p, the card judge on their runs, then the on-phone checklist (4p) for the user |

Ask the user before anything over about $1 or 15 minutes, unless they already asked for that tier.
Don't run two tiers at once: they compete for CPU and the live app starts slowly under load.

## 1. Preflight

- `git status`: note the branch and commit under test; the report is about that commit.
- `.env` exists with `ANTHROPIC_API_KEY`. Never print it.
- Tier 1 needs `samples/external/shapiro-destiny-israel-to-ukraine.txt` (and for `FULL=1`,
  `shapiro-destiny-35min.txt` and `chomsky-foucault-full.txt`). If missing, make them with
  `tools/make-replay.py` as shown in DEVELOPER.md ("Test inputs").
- Tiers 2–3 need `ffmpeg`, `sox` and the BlackHole 2ch device. `tools/live-test.sh` checks these and
  says what is missing. Installing BlackHole needs the user's password: ask them to run
  `brew install blackhole-2ch`. Don't change the system's default audio devices.
- Theseus must not be running (the live script refuses). Quit only an instance you started.
- First live run on a machine: macOS asks the user to allow the microphone. Tell them; never approve
  permission prompts yourself.

## 2. Run

Run each tier in the background and wait for it to finish; don't poll.

```bash
make test                   # tier 0: offline unit tests, free
make test-replay            # FULL=1 for the scored benchmarks
make test-live              # SPEED=1.5 by default
make test-live-long         # release candidates only
make test-ios               # iPhone app in the Simulator: FILE=<transcript> to replay another one
make test-live-phone        # tier 2 with the phone's settings
python3 tools/judge-cards.py runs/<run> [runs/<run> …]   # Opus re-checks every card (~$0.08 each)
make test-report RUN=runs/<test dir>                      # rebuild REPORT.md with the cards judged wrong
```

The Simulator has no speech recognition: never report live listening or speaker labels on the iPhone as
tested from the Simulator. A rebuilt Mac app may need the microphone allowed again (System Settings →
Privacy & Security → Microphone); if a live run stays on "Starting…", ask the user to allow it.

Outputs: `runs/test-<stamp>/REPORT.md` (tier 1) and `runs/test-live-<stamp>/REPORT.md`,
`video.mp4`, `frames/` (tiers 2–3). `runs/` is gitignored and goes with the worktree; each tier copies its
results, without the frames, to the shared `theseus-media` folder if this Mac has one. After judging cards or
rebuilding a report, run `make keep RUN=runs/<test dir>` to update that copy.

If a run fails part-way, read the error, fix what is in reach (missing input, app not built), and run
that tier again once. Don't loop.

## 3. Look, don't just read

The checks can't judge everything. For each live run, open 4–6 frames spread over the run
(`frames/f00100.png` etc.; there are two per second) and check:

- Focus mode: transcript and sidebar hidden while listening.
- The map is readable at its zoom and shows the topic being discussed; nothing cut off.
- 2–3 cards on screen in busy stretches; card text fits.
- The status line and Listen button look right. (Known capture artifacts, not bugs: the Listen
  button can render blank and the selected sidebar row black in recorded frames.)

For iPhone screenshots (`runs/test-ios-<stamp>/`), check: the live screen's Now panel (latest points, Show All Points), the
"Researching" placeholder and cards; the earlier-topics list shows Agreed / Contested / Unresolved; the recap, Map
(root visible), Cards and Transcript tabs; nothing clipped in portrait.

For every card in the reports, judge whether it is correct given its sources. For a release candidate,
run `tools/judge-cards.py` on the runs and rebuild the reports: each one lists the cards it marks wrong. Read them
and say whether each really is wrong. One or two wrong cards in a long discussion of 30 to 40 is within the target
(AGENTS.md, "Rules"). **More than that blocks the release, even if every other check passes.** In a run with fewer
than 30 cards the report says YOUR CALL for one or two: give the user the count and the cards, and let them decide.

Live reports also check the app's processor use and memory (DEVELOPER.md, "The processor and memory checks").
A FAIL there is a real regression: report it with the numbers and don't raise the limit to make it pass. YOUR CALL
means other work kept the Mac too busy to judge: run that tier again when nothing else is running, once.

For speaker labels, read 5–10 transcript lines from `library/<session>/transcript.jsonl` and check the speaker
changes match the turns.

## 4. Report back

Write a short summary for the user, in this order:

1. PASS, FAIL or YOUR CALL, the commit tested, and which tiers ran.
2. The numbers that moved compared with the previous version's report: cost per
   hour, card count and latency, line length, central-question changes, map score.
3. Anything wrong you saw in the frames or cards, with the frame or card.
4. The video (`video.mp4`) and the `REPORT.md` files attached.
5. The human test checklist (end of the report) when tiers 1–3 pass, as the next step. For the iPhone,
   the on-phone checklist (DEVELOPER.md, tier 4p): first-run download, a 5-minute two-person chat,
   a minute locked (cards pause, by design), a call partway through, a headset connected partway
   through, then the recap.

Keep the run folders until the user has looked.

## Changing the targets

Release targets live in `TARGETS` at the top of `tools/test-report.py` and are described in
DEVELOPER.md. Change both together, and only when the user agrees to new goals.
