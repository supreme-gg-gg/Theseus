# Developer guide

## Build and run

Everything goes through `make`. Run `make` alone to list the targets.

| Command | What it does |
|---|---|
| `make build` | Compile (debug). The command-line tool is `.build/debug/Theseus`. |
| `make test` | Offline unit tests (`Tests/TheseusTests`): card rules, map edits, wake phrase, caching layout, pricing, shared session files, podcast-mode export and suggested edits, and what happens when a call fails or the session ends first. Free: tests never get an API key, and a stand-in (`StandInClaude`) answers for Claude. |
| `make app` / `make release` | Build the app into `build/` (debug / optimised), named after its branch (below). |
| `make apps` | List every copy of Theseus on this Mac and which are stale; `ARGS=--trash` clears those out (below). |
| `make run` | Build the app and open it. |
| `make open RUN=runs/<dir>` | Open a command-line run in the app. |
| `make library` | Open the app with `runs/` as its session library, to browse all runs. |
| `make replay FILE=<file> [OUT=<dir>] [ARGS="…"]` | Replay a transcript or recording (below). |
| `make score RUN=<dir> REF=<reference.md>` | Score a run's map against a reference tree (below). |
| `make ios` | Build the iPhone app for the Simulator (below). |
| `make ios-device` | Build, install and open the app on an iPhone connected by cable. Keeps its chats and API key, and prints the day it stops opening (below). `tools/ios-device.sh --check` does everything but install. |
| `make test-ios` / `make test-live-phone` | iPhone tests (see Testing). |
| `make keep [RUN=<dir>] [FEATURE=<name>] [NOTE="…"]` | Copy `runs/`, or one folder, to the shared media folder (see "Keeping demos and runs"). |
| `make icon` | Rebuild `Resources/AppIcon.icns` from `Resources/Icon/AppIcon-1024.png`. |
| `make clean` | Remove build outputs. Keeps `runs/`. |

Use `make app` rather than Run in Xcode: the app needs its `Info.plist`, which holds the permission texts. `open Package.swift` is fine for editing in Xcode.

Dev builds are signed ad hoc, so macOS may ask for Microphone or Documents access again after a rebuild. If the session sidebar comes up empty, the rebuilt app may have lost Documents access; allow it in System Settings → Privacy & Security.

### Installing it on your own Mac

For a copy to keep in Applications, sign it with an Apple Development certificate. A free Apple account is enough: make the certificate in Xcode → Settings → Accounts → Manage Certificates.

```bash
security find-identity -v -p codesigning                       # prints the certificate's name
SIGN_IDENTITY="<that name>" make dmg                             # then move build/release/Theseus.app to Applications
```

An ad hoc signature is different for every build, so macOS sees each update as a new app and asks for its permissions again. With a certificate the identity stays the same, so an update keeps them. **Don't share this app or its DMG:** the signature contains the certificate's name, which can include your name or email address. To share, use `make dmg` without `SIGN_IDENTITY`, or the Release workflow ([docs/releasing.md](docs/releasing.md)). For the iPhone, see "How long it opens" below.

### Versions

The version in both apps comes from the release tags. Nobody edits a number: `tools/build-label.sh` writes it into the app on every build, by `make`, the Release workflow or Xcode's Run on the iPhone app. It shows in **Theseus → About** on the Mac and at the bottom of **Settings** on the iPhone, with the number of commits in brackets.

| Version | The code it was built from |
|---|---|
| `1.2.0` | Exactly the release v1.2.0 |
| `1.2.0+dev.3` | 3 commits after that release |
| `1.2.0+dev` | That release, with uncommitted changes |
| `0.0.0+dev` | Unknown: a download without git, or a shallow clone |

The build fetches release tags it doesn't have yet, so a release made on GitHub counts right away. Offline it uses the tags it has, and can then name an older release. `0.0.0` in `Resources/Info.plist` and the Xcode project is only a placeholder: leave it.

### Telling copies apart

A build from a clean `main` is called "Theseus". Any other build carries its branch in the file name and in Finder, Spotlight, the Dock and the menu bar, such as `build/Theseus (review-edits).app`; on a detached HEAD it carries the commit, and changed files on `main` make it "Theseus (main)". **Theseus → About** shows the branch, commit, build date and whether there were uncommitted changes. `tools/build-label.sh` does the naming (`tools/build-label.sh path` prints where `make app` puts the app). Releases (`make dmg` and the Release workflow) are always plain "Theseus". All Mac builds share one bundle identifier, so they share sessions, settings, the saved key and the microphone permission. iPhone builds carry the same details in their `Info.plist`; the app's name stays "Theseus".

`make apps` lists every copy with its branch, commit, build date and size, and changes nothing. A copy is stale when its branch is merged into `origin/main` or gone, or a newer build of the same branch exists, so run `git fetch` first.

- `make apps ARGS=--trash` moves the stale copies to the Trash and makes macOS forget copies that are gone.
- `tools/app-copies.py --trash "<path>"` moves one copy you name, such as one listed as "unknown".
- `tools/app-copies.py --keep review-edits` protects a build by branch, name or path; `--unkeep` undoes it.

It never moves a copy that is running, or one in a folder with uncommitted or unpushed work, and only moves `.app` bundles: sessions, recordings, settings, the Keychain, branches and worktrees stay as they are.

### Launch flags

App launch flags (after `open "$(tools/build-label.sh path)" --args`):

- `--open <session dir>` opens a session or run folder. `--library <dir>` uses another folder as the session library.
- `--env-file <path>` takes the API key from a `.env` file and never reads the Keychain. The make targets pass it when `.env` exists, so rebuilt apps don't trigger Keychain prompts.
- `--input-device "<name>"` listens to another input (a USB interface, or the BlackHole loopback for test audio). `--listen` starts listening on launch, and must be the last argument: macOS reads launch arguments in pairs, so a flag that takes no value anywhere else swallows the next one, and the app starts with no window. `--input-file <audio>` feeds a recording into the live speech path instead of the mic (`--input-speed N`).
- `--record-frames <dir>` saves a PNG of the window as it looks on screen twice a second (no Screen Recording permission needed; the window is in the background, so its toolbar is greyed out), for scripted demo videos, tests and screenshots (an open sheet or Settings goes to `panel-1.png`). `-showTranscript YES` opens the transcript panel, and `-podcastMode YES` turns podcast mode on for that launch only.
- `--film-sheet <pictures a second>` (with `--record-frames`) also saves every picture of the open sheet to `<dir>/sheet/`, named with its time in milliseconds and drawn as it looks in front, though the app stays in the background. `tools/film-gif.py` makes a GIF from them.
- With `--record-frames` the app counts as a **test launch** (`TestLaunch.swift`): it stays in the background without taking focus, doesn't offer to reopen windows, quits cleanly on `kill <pid>` (forced after 5 s if it is stuck), and writes a crash to `<dir>/crash.txt` and exits instead of showing "Theseus quit unexpectedly". Use it for every scripted launch, and check for `crash.txt` afterwards.
- `-sessionLanguage zh-Hans` holds new sessions in that language for this launch only (a `SessionLanguage` id; see [Languages](#languages)). The iPhone app takes it too.
- `--show recap|outline|export|settings|ask|researching|project|add-sessions|new-project|moment` opens that on launch (`researching` shows a card on its way, without a call; the project ones use the library's first project, and `moment` opens the first place its newest answer points to). `--show project:theme1*6,moment1.2*5,sessions*4` goes through a project's page step by step, for a recording ([ProjectTour.swift](Sources/Theseus/ProjectTour.swift) lists the steps). With `--record-frames`, `--show moment-preview` and `--show name-speaker` open those pop-ups in the session given by `--open`; `name-speaker` also needs `-showTranscript YES`, and `--appearance light|dark` sets the look, for screenshots.
- `--export-steps "<steps>"` (with `--record-frames` and `--show export`) works the Export Episode sheet without clicks, one step after another, separated by commas. Each step calls what its button or key calls, and what happened is written to `steps.txt`. While the screen is locked the frames are drawn by the app itself, so switches and glass can look different from the real window.
  - Suggestions: `suggest` (presses Suggest Edits and waits; this calls Claude), `cut:N`, `uncut:N` or `cut:all`, `focus:N` (chooses suggestion N; `focus:none`), `key:up` and `key:down` (the one before or after), `context:S` (the seconds played either side), `words` (Show Words: transcribes on this Mac and waits).
  - Listening without sound: `play:N` or `play:all` presses a suggestion's **Original** and **With Cut** with the sound written to `original-N.wav` and `with-cut-N.wav` instead of the speakers. Transcribe the two (`Theseus transcribe`) to check that the first has the words and the second doesn't. Put it last: after it the player stays off the speakers, so a later `sound` step hears nothing.
  - Listening through the real output without anyone hearing it: `mute` first (turns the output down by 80 dB, which is silence to a person and still a signal to measure), then `press:play` or `key:space` (the play button), `original:N`, `with-cut:N` (a suggestion's two listen buttons), `sound` (waits for sound to reach the output and writes how long after the last press that was) and `ended` (waits for it to stop by itself). **A step that plays without `mute` before it is heard on the Mac.**
  - The waveform: `seek:S` (a click at S seconds), `nudge:S`, `key:left`, `key:right`, `zoom:in|out|all|focus` or `zoom:FACTOR`, `scroll:S`, `trim-start:S`, `trim-end:S`.
  - A suggestion's edges (choose it first): `edge-start:S`, `edge-end:S` (a drag to S seconds, snapping as a drag does), `step-start:±1`, `step-end:±1` (the word arrows), `edge-reset`.
  - Chapters: `chapters` (opens the sheet and waits for the list), `chapter-title:N=TITLE`, `chapter-remove:N`, `chapters-reset`, `chapters-save:<path>`, `chapters-cancel` and `chapters-close` (Done). Each writes the list to `steps.txt`. Steps are separated by commas, so a title can't have one.
  - The rest: `loudness:on|off`, `save:<path>` (exports), `save-start:<path>` and `suggest-start` (without waiting), `shot:<name>` (copies the sheet to `shot-<name>.png`, and a sheet over it to `shot-<name>-2.png`), `wait:<seconds>`, `sheet` (its size, and whether it can be resized), `close` and `state` (what the buttons show, the playhead, the trimmed ends, the episode length). `steps.txt` ends with the longest the main thread made anything wait; the twice-a-second screenshots themselves hold it for 0.2 to 0.4 s.
  - **Run this after changing playback or loudness**, on a recording of 20 minutes or more with saved suggestions: `--export-steps "mute,original:1,sound,ended,with-cut:1,sound,ended,cut:1,press:play,sound,press:play,loudness:off,press:play,sound"`. Every `sound` line should be under a second in a debug build and about 0.15 s in a release build. The unit tests use a few seconds of audio and can't show a press that waits for a whole episode to be worked out: that is how a play button that took 5 s to answer got through.
- `--import-steps "<steps>"` (with `--record-frames`) imports recordings without clicks: it drops files, presses the buttons of the sheet and the list, listens, closes the window, loses the connection and quits. Every step and its result go to `import-steps.txt`; the steps are listed in `ImportSteps.swift`. `offline:on` first makes it free, since no call reaches Claude, and `replies:FILE` lets a whole import run for free with made-up replies. **Run this after changing the queue:** three short clips through a live session, a lost connection, a closed window and a quit, then a second launch on the same `--library` to see them finish:
  ```bash
  "$(tools/build-label.sh path)/Contents/MacOS/Theseus" --env-file "$PWD/.env" --library /tmp/import-lib --record-frames /tmp/frames --input-file talk.wav --import-steps "drop:a.m4a|b.mp3|c.m4a,until:read,import,until:lines,listen:on,until:paused,wait:5,listen:off,until:working,offline:on,until:waiting,offline:off,until:working,close-window,wait:5,dock,until:map,quit"
  ```
- `--playback <run folder>` shows a saved run as if it were happening: its lines, cards and map edits arrive at their recorded times, and the "Discussing now" outline follows the talk (`--playback-speed N`, default 2). There are no API calls and no microphone. Use it with `--record-frames` for the README GIF, which is ten minutes of talk at 24 times its speed. Frames are saved opaque and the GIF uses no transparency, so it shows the same in every viewer; 128 colours keep the reds and greens apart, and no dithering keeps it near 5 MB. Every demo in the README and the user guide is in dark mode, so film with `--appearance dark`:

  ```bash
  open -n "$(tools/build-label.sh path)" --args --library /tmp/demo-lib --playback "$PWD/runs/<run>" --playback-speed 12 --appearance dark --record-frames /tmp/frames
  ffmpeg -framerate 4 -start_number 4 -t 24 -i /tmp/frames/f%05d.png -vf "format=rgb24,scale=900:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:reserve_transparent=0:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" -gifflags -offsetting-transdiff docs/images/mac-demo.gif
  ```

  `docs/images/podcast-mode-demo.gif` shows the Export Episode sheet on the made-up interview that `tools/make-edit-test.sh` makes (as `audio/take-01.caf` in a session folder with a `meta.json`), worked with `--export-steps` and filmed with `--film-sheet 5`. The steps are a minute of real time and one Suggest Edits call (4 cents). `tools/film-gif.py` then leaves out or speeds up the parts with little to read: the search (7.5 times), the two listens (about 2.5) and the play across the cut (1.7). Take the times of the parts from the names of the pictures. It keeps only what changed in each frame, which is why 32 seconds fit in 2.5 MB.

  ```bash
  open -g -n "$(tools/build-label.sh path)" --args --library /tmp/demo-lib --open "/tmp/demo-lib/<session>" --show export --appearance dark -podcastMode YES --env-file "$PWD/.env" --record-frames /tmp/film --film-sheet 5 --export-steps "mute,wait:2,suggest,wait:2.5,focus:4,wait:2.5,original:4,ended,wait:0.8,with-cut:4,ended,wait:1,step-end:-1,wait:1.8,step-end:1,wait:1.5,cut:4,wait:2.5,press:play,wait:5.5,press:play,wait:1,save:/tmp/bike-lanes.m4a,wait:2.5"
  tools/film-gif.py --colors 160 /tmp/film/sheet docs/images/podcast-mode-demo.gif 3.4-5 5-19:7.5 19-24:1.1 24-34.5:2.7 34.5-35.3 35.3-41.5:2.5 41.5-48.3 48.3-54:1.7 54-61
  ```

  The two projects demos are tours of a made-up library, with no calls. `steps.txt` beside the frames says when each step began, which is what the captions are timed by:

  ```bash
  "$(tools/build-label.sh path)/Contents/MacOS/Theseus" --library /tmp/demo-lib --record-frames /tmp/frames --appearance dark --film-sheet 4 -showTranscript YES --show "project:theme1*5,moment1.1*4,back*3,theme4*5,evidence1.1*5,answers*6"      # projects-demo.gif
  "$(tools/build-label.sh path)/Contents/MacOS/Theseus" --library /tmp/demo-lib --record-frames /tmp/frames --appearance dark --film-sheet 4 -showTranscript NO --show "project:new*3.5,open2*3,session1*4,claim1*5,session2*3,topic1*5,recap3*6"      # projects-session-demo.gif
  ```

  `docs/images/import-demo.gif` is `--import-steps` on the same library with an audio file read by `tools/read-aloud.sh`: `drop-on`, `title`, `import`, `list`, `until:ready:1` and `open:1`. It makes real calls (about 10 cents with the comparison to the project). `docs/images/iphone-demo.gif` and `iphone.png` come from `tools/ios-sim.sh samples/sample-discussion.txt` in a Simulator set to dark (`xcrun simctl ui <device> appearance dark`), recorded with `xcrun simctl io <device> recordVideo` (about 25 cents).

**Live audio test.** With [BlackHole](https://github.com/ExistentialAudio/BlackHole) installed, audio played into it reaches the app's real microphone path, with no speakers or room noise. On-device recognition holds up at 1.5x speed but garbles words at 2x.

```bash
ffmpeg -i clip.mp3 -ac 1 -filter:a atempo=1.5 clip-1.5x.wav
open "$(tools/build-label.sh path)" --args --env-file "$PWD/.env" --input-device "BlackHole 2ch" --record-frames /tmp/frames -showTranscript YES --listen
sox clip-1.5x.wav -t coreaudio "BlackHole 2ch"
ffmpeg -framerate 2 -i /tmp/frames/f%05d.png -i clip-1.5x.wav -c:v libx264 -pix_fmt yuv420p -shortest demo.mp4
```

## Shared session files (`.theseus`)

One JSON document per session, written and read by `SessionFile.swift` in both apps: `format` (`theseus-session`), `version` (1), `meta`, `lines`, `cards`, `map`, `usage`, `mapEdits` (the text of `map-edits.jsonl`) and, if there are any, `notes` (reasoning notes). `summary.json` is left out because it is rebuilt. Raise `currentVersion` when an older app could no longer read the file correctly, including for a new case in a saved enum; older apps then ask for an update instead of failing. The type `app.theseus.session` is declared in both `Info.plist` files.

A received session keeps its id. If one copy's transcript continues the other's, they become one session again (the longer transcript wins, cards from both are kept); if both were continued separately, the received one is saved next to the one here.

To try it without AirDrop: `open -a "$PWD/$(tools/build-label.sh path)" file.theseus` on the Mac. In the Simulator, `xcrun simctl openurl <device> file://<path inside the app's container>`, or the debug flag `-receive <file>`; `-replay <file> -continueLatest` plays a transcript into the newest saved chat.

## iPhone app

`iOS/Theseus.xcodeproj` builds the iPhone app (iOS 27, portrait). It compiles the shared engine in `Sources/TheseusCore` and `Sources/SharedUI` together with its own screens in `iOS/App`; the folders are synchronised, so a new file in any of them is picked up without editing the project. FluidAudio comes in as a Swift package. The phone runs the engine with the short-chat profile (`EngineProfile.shortChat` in `ModelProvider.swift`): quicker map steps, unprompted cards on Opus with one search, no periodic regrouping, a final global pass at End, and a $2.50 per-chat ceiling on unprompted cards (a 20-minute chat measured $0.40–0.77).

- **Simulator:** `make ios` builds; `make test-ios [FILE=transcript.txt]` replays a transcript through the live screen, ends the chat and saves screenshots of every screen to `runs/test-ios-<stamp>/` with the session folder. The Simulator has no on-device speech recognition, so listening and speaker labels need a real iPhone. For layout changes, a debug build launched with `-showLive <session folder>` shows a saved session as the live screen without any API calls (Pause and Resume work; don't End it, which runs the final pass); add `-showResearching YES` to show a card on its way.
- **Your iPhone:** open `iOS/Theseus.xcodeproj` in Xcode, pick your team under Signing & Capabilities, choose the phone and Run. Turn on Developer Mode on the phone (Settings → Privacy & Security). The API key is pasted in the app's Settings and kept in the phone's Keychain.
- **How long it opens:** an app signed with a free Apple account stops opening after 7 days; its chats stay, and installing again brings it back. `make ios-device` prints the date. It asks Apple for a new profile when the saved one has under 3 days left (the old one moves to `Provisioning Profiles (set aside)` beside Xcode's folder), signs the app from scratch, and installs nothing if the signature or the profile is wrong (`tools/ios-signing.py`).
- **Debug launch arguments** (Debug builds only): `-replay <file>` plays a transcript into a new chat, `-replaySpeed N`, `-endAfterReplay`; `-showSettings`; `-openLatest recap|map|cards|transcript`; `-library <dir>`. The key can come from `ANTHROPIC_API_KEY` in the launch environment (`SIMCTL_CHILD_ANTHROPIC_API_KEY` with `simctl launch`), which `tools/ios-sim.sh` does from `.env`.

## Credentials

The app looks for a Claude credential in this order: `ANTHROPIC_API_KEY` in the environment (or the `--env-file` the make targets pass), the key saved in Settings (Keychain), then an `ant auth login` sign-in (Mac only). Settings shows which one is in use.

The command line reads `ANTHROPIC_API_KEY` from `./.env` (or `--env-file`) or the environment, and **never reads the Keychain**, so scripted runs don't trigger macOS permission prompts. `.env` is gitignored.

## Testing

Testing has a free tier 0 and four paid tiers, plus iPhone checks that reuse them. Run them in order: each one is slower and costs more than the one before, and the next is only worth running once the previous passes. Every tier writes one `REPORT.md` with the numbers and a PASS / FAIL table against the release targets. For a coding agent, the `test-theseus` skill (`.claude/skills/test-theseus/SKILL.md`) runs the tiers and summarises the report.

| Tier | Command | What it covers | Time, cost |
|---|---|---|---|
| 0. Unit | `make test` | The engine's rules offline: which cards are shown or dropped, map edits, wake and hedge phrases, replay parsing, the cached prompt layout and when it is refreshed, pricing. No model calls. | seconds, free |
| 1. Replay | `make test-replay` | The engine on two transcripts, headless: cards, map, cost, failed calls. `FULL=1` adds the two long benchmarks and scores their maps against the reference trees. | ~5 min, ~$0.30 (`FULL=1`: ~45 min, ~$5) |
| 2. Short live | `make test-live` | 6 minutes of a real debate at 1.5x through the app's microphone path, with a screen recording: speech recognition, speaker labels, line length, card latency, focus mode, the map in the window, and the app's processor use and memory. | ~6 min, ~$0.20 |
| 3. Long live | `make test-live-long` | The same over 60 minutes of talk (40 at 1.5x): cost per hour, central-question stability, map size over time. Before a release only. | ~42 min, ~$1.50 |
| 4. Human | The checklist at the end of every report | Two people record a real conversation with the Mac's own mic and note what to fix next. After tiers 1–3 pass. | 30 min |

**iPhone.** The engine is shared, so the Mac tiers already test most of the phone. These cover what differs:

| Tier | Command | What it covers | Time, cost |
|---|---|---|---|
| 1b. iPhone replay | `make test-ios` | The engine with the short-chat profile, through the iPhone app in the Simulator: live screen, recap, map, cards and transcript tabs, as screenshots. | ~3 min, ~$0.20 |
| 2p. Phone settings, live | `make test-live-phone` | Tier 2 with the phone's profile (`--profile short`): the shared speech, speaker-label and line-splitting code with the phone's pacing, on the Mac's audio path. | ~6 min, ~$0.25 |
| 4p. On the phone | By hand, on your iPhone | First-run download, a 5-minute two-person chat, a minute with the screen locked (transcription goes on; cards and the map pause until it is unlocked), a call partway through, plugging in or connecting a headset partway through, then the recap. The Simulator can't do any of this. | 15 min |
| Card check | `python3 tools/judge-cards.py runs/<run> …`, then `make test-report RUN=…` | Opus with web search re-checks every card in one or more runs and counts wrong ones; the report then lists them, and fails on more than two. Part of every release candidate (on the tier 1–3 runs), and used when comparing card models or prompts. | ~$0.08 a card |

`replay --profile short` runs the CLI with the phone's settings, and `--card-model M` swaps the unprompted-card model. `summary.md` breaks the time and cost down by step, from the run's `calls.jsonl`.

**Release targets** (checked in the report; set in `TARGETS` at the top of `tools/test-report.py`): at most $2 per hour of talk on the Mac (on the iPhone, under $0.80 per 20-minute chat); no failed model calls; an easy question answered within 10 s without a search, and one about a figure searched (sample discussion); live median card latency at most 45 s; live median line at most 60 words; in a live run the app uses at most 22% of one processor core while the clip plays and at most 600 MB of memory; the central question changes at most once per 10 minutes of talk; at most two cards the card judge marks wrong (n/a until `tools/judge-cards.py` has been run on the run). That is the accuracy target for a long discussion of 30 to 40 cards. It isn't scaled down: with fewer than 30 cards, one or two wrong ones show as YOUR CALL. The report lists every card marked wrong with the reason, whatever the result. The map score from `FULL=1` (coverage, wrong nodes, wordiness) has no hard target yet: compare it with the previous version's score. The latest scores on the Shapiro debate are in [docs/design.md](docs/design.md), under "Why two calls".

**Setup, once:**

- `.env` in the repo root with `ANTHROPIC_API_KEY=…`.
- For tier 1: the replay transcripts in `samples/external/` (gitignored; make them with `tools/make-replay.py`, below).
- For tiers 2–3: `brew install ffmpeg sox blackhole-2ch` (BlackHole is a loopback audio device, and installing it asks for your password). Then run `make test-live` once while watching: macOS asks to allow microphone access for Theseus. The clips download on first use with `tools/fetch-clip.sh` into `samples/external/audio/` (gitignored).

**How the live tiers work** (`tools/live-test.sh`): the clip is sped up to 1.5x (recognition holds up at 1.5x and garbles at 2x) and played into BlackHole with `sox`. The app is launched with `--input-device "BlackHole 2ch" --record-frames <dir> --listen`, so it hears the clip exactly as it would hear a mic, with no room noise, and saves its window twice a second. After the clip the app keeps running for a minute so the last cards land, then it is quit, and the frames and audio become `video.mp4`. While it records, the app also writes its own processor time, the frame recorder's share of it, its memory footprint and how busy the whole Mac is to `frames/perf.csv` every 5 s. This adds no time and no calls. Nothing else may use the app while it runs: the script refuses to start if Theseus is already open.

**Reading a report:** start with the PASS / FAIL line. For live runs, watch `video.mp4` and check that the map stays readable and follows the talk, the cards are right, and speakers land on the right people. More wrong cards than the accuracy target allows (one or two in a long discussion of 30 to 40) block a release even when every check passes. Keep each version's `REPORT.md`, so the next version has numbers to compare with.

**The processor and memory checks** exist so that a change which makes the window redraw or recompute too often is caught by a test, not by a warm laptop. The processor figure is the median of the 5-second windows while the clip plays, with the frame recorder's own cost taken out: taking and compressing two pictures a second costs about 25% of a core, twice what the app itself uses. The limits have room for normal variation and are for the tier as it runs (debug build, 1.5x, speaker labels on), so they are not what a person sees in normal use: a release build listening at normal speed uses about 10% of a core and 330 MB. Cards and map updates arriving add about 3 points, and each time the map redraws it takes about 120 MB of graphics memory for a few seconds. If the Mac was more than half busy with other work, a processor result over the limit shows as YOUR CALL: run it again when the Mac is quieter. To find what is using the processor, attach the profiler to a running copy: `xcrun xctrace record --template "Time Profiler" --attach <pid> --time-limit 60s --output run.trace`, and open the trace in Instruments.

`make test-report RUN=runs/<test dir>` rebuilds a report, for example after scoring a run by hand.

### Keeping demos and runs

`runs/` is gitignored and goes when its worktree is deleted. To keep demos, screenshots and runs for later reviews and demo videos, make a folder called `theseus-media` beside the main checkout (or set `THESEUS_MEDIA` to another one). Every worktree then shares it, and each test tier copies its results there when it finishes. Without the folder nothing is copied.

`make keep` copies the rest, to `theseus-media/<feature>/<item>/`, and adds a line to that feature's `NOTES.md`. The feature is the branch name unless you give `FEATURE`. To save something from outside `runs/`, or under another name, use the script: `tools/keep-media.py /tmp/film --feature import-recordings --as demo --note "…"`. End the name in `-private` when it holds a real person's own recording or session.

It only copies: the originals stay, and a file already there is replaced only by a newer one. It leaves out `.env` files, any text file with an API key in it, built apps, Instruments traces and the frame recorder's numbered pictures (`--frames` keeps those).

## Test from the command line

The app binary is also a command-line tool. It runs the real engine (same prompts, scheduler, cards and map) without the window, so a test needs no clicking and can be driven by a script or a coding agent. Run it from the repo root so `.env` is found.

```bash
make replay FILE=samples/sample-discussion.txt
make replay FILE=samples/external/shapiro-destiny-35min.txt OUT=runs/my-test ARGS="--proactivity eager"
.build/debug/Theseus transcribe ~/Podcast/s1e03.m4a -o samples/external/s1e03.txt --speakers
.build/debug/Theseus help
```

`transcribe --speakers` tells the voices apart as `import` does (below) and writes `Speaker n: text` lines. Replay reads such labels back (when most lines start with a short `Name:`), so a labelled transcript tests speaker-aware prompts without audio. The speaker model downloads from Hugging Face on first use.

`.build/debug/Theseus import <recording> --out runs/<name> --date YYYY-MM-DD` makes a session from a finished recording: the transcript with speakers, the argument map and a list of claims to check, with no cards and no web searches. It writes the same files as `replay`, and `summary.md` also has the time of each step. If it is stopped, the same command carries on where it was, in a new process too; `--force` starts over. It exits with 0 when the session is finished and 3 when it stopped, with the reason. How it works: [docs/architecture.md](docs/architecture.md#importing-a-recording).

`.build/debug/Theseus episode <session folder> -o out.m4a` exports a podcast-mode recording as the app does, with `--start S`, `--end S` and `--as-recorded` (no levelling). It makes no API calls. To test recording without a microphone, launch the app with `-podcastMode YES --input-file <audio> --listen`.

`.build/debug/Theseus suggest-edits <session folder or audio file>` runs Suggest Edits as the Export Episode sheet does: it transcribes on-device, sends the transcript to Claude, checks the answers and prints each suggestion (time, length, the words to cut, the words after) with the ones the rules dropped and the cost, about $0.20 for 25 minutes. `-o out.m4a` writes the episode with every suggestion cut, to listen to or to transcribe again. `--save-words FILE` and `--words FILE` save and reuse the timed transcript, `--no-call --transcript FILE` stops before the call and writes the text Claude would see (free), and `--json FILE` saves the suggestions. Nothing in a session folder is changed.

`.build/debug/Theseus chapters <session folder>` prints the chapters the Chapters sheet would show, with the session's saved cuts and titles. It is free: it transcribes on-device when the session has no saved words. `--start S`, `--end S` and `--no-cuts` try another trim, `-o FILE` writes the list, `--save-words FILE` and `--words FILE` save and reuse the timed transcript, and `--explain` shows each topic visit, the lines it covers and where it was found. Nothing in the session folder is changed.

To test it on a recording with known answers, `tools/make-edit-test.sh` reads `samples/edit-test.txt` aloud with two of the Mac's voices (free, needs `sox`), and `samples/reference/edit-test.md` lists the six planted false starts and the decoys that must stay. Then transcribe the `-o` file again and read the joins: a count of suggestions doesn't show a cut that leaves a word behind. On real talk, read every suggestion against the transcript.

The run report also gives the median card latency: seconds from the end of the oldest line the look hadn't read yet to the card, so the longest the claim can have waited. (Before December 22 it counted from the newest line, which left out the wait for the look.) Step mode leaves out the time the calls take; use `--speed` or a live run for the real figure.

`.build/debug/Theseus project new|list|add|index|ask|file|links|themes … --library DIR` works with projects without the window: `index` prints what the lookup reads (free), and `ask` answers questions as the project's page does, with times and cost. `file` connects the sessions that aren't connected yet and writes where the themes stand, as the app does after a session (about 6 cents for each session after the first); `links` and `themes` print the result (free). It needs `--library`, so a test never writes into your own sessions. `replay … --library DIR --project <name or id> --title "Episode 5: …"` puts the replayed session in a project, so questions in the transcript can be about earlier ones.

Replay options (pass through `ARGS`): `--model` (research), `--map-model`, `--proactivity off|quiet|balanced|eager`, `--outline FILE`, `--date YYYY-MM-DD` (when the talk took place, for an old clip), `--lines A-B`, `--no-map`, `--map-step one|two` (the live map step in one call or two; the default is two with `--profile mac` and one with `--profile short`), `--reasoning on|off` (notes also need `--proactivity eager`), `--card-search cheap|card` (who searches for unprompted cards), `--speed N`, `--quiet`. The exit code is 0 when every call succeeded and 3 when any failed.

- **Step mode (default):** time is simulated. Each line advances the clock by how long it takes to say (about 150 words a minute, or the real timestamps for audio). After each line the scheduler runs and the replay waits for every call that line triggered. Pacing rules behave as live, runs are comparable, and a run goes as fast as the model answers.
- **Real-time mode (`--speed 4`):** the transcript plays at 4x and calls take their real time, so you can see whether cards arrive late.

Each run folder (`runs/` is gitignored) holds:

- `summary.md`: every card with its line, verdict, confidence and sources; every claim that was looked up without giving a card; every reasoning note; every flag with its outcome and the reviewer's reason; the final map as an outline; time and cost of each step, what came of its calls, and why the rules dropped anything; errors. **Start here.**
- `events.jsonl`: every call start and end, card and map update, in order.
- `calls.jsonl`: one line per model call: the step, model, tokens, seconds, cost, what came of it and why the rules dropped anything from it. The apps write it for real sessions too. The names are OpenTelemetry's for generative AI (`gen_ai.*`, ours are `theseus.*`), so that a trace exporter could send the lines as they are. As there, `gen_ai.usage.input_tokens` includes the cached ones.
- `map-edits.jsonl`: every map change with the node before and after, and for each quick step the topic and point the talk was on and the first line on it.
- `transcript.jsonl`, `cards.json`, `notes.json` (reasoning notes), `map.json`, `meta.json`, `summary.json`: the same session files the app writes.

In the app, **Developer → Open Run Folder… (⇧⌘O)** or `make open RUN=…` shows a run as it ended. Nothing calls the model unless you add lines.

### Test inputs

- `samples/sample-discussion.txt`: a short, sprawling made-up debate with hedged claims, two "Hey Theseus" questions (one needs a search, one is general knowledge), a tangent and an off-track break.
- `samples/sample-discussion-zh.txt`: the same kind of made-up debate in Chinese, with speaker names, one false figure and two questions asked with the Ask button (lines that start with `[ask]`; one needs a search, one is general knowledge). `tools/read-aloud.sh` reads it aloud in two of the Mac's voices, to test listening without a room: see [Languages](#languages).
- `samples/sample-discussion-zh-terms.txt`: a made-up Chinese chat about AI tools with some thirty English terms and names dropped in (and one false claim), to see what the recognizer set to Chinese makes of them and whether the cards still hold.
- `samples/edit-test.txt`: a made-up interview with six planted false starts among things that must not be cut (emphasis, a corrected year, a tangent, a long pause, an echo); `tools/make-edit-test.sh` turns it into audio, and the answer key is `samples/reference/edit-test.md`.
- `samples/reasoning-test.txt`: a made-up 5-minute debate with five planted reasoning problems among ordinary disagreement; the answer key is `samples/reference/reasoning-test.md`. Notes only show on Eager: `make replay FILE=samples/reasoning-test.txt ARGS="--proactivity eager"`.
- `tools/make-replay.py` turns a public transcript page into a replay file (one utterance per line, speaker names dropped, long turns split as the live recogniser would). Output goes to `samples/external/`, which is gitignored because the transcripts belong to their publishers.

```bash
python3 tools/make-replay.py https://lexfridman.com/ben-shapiro-destiny-debate-transcript \
    --start 01:08:30 --end 01:14:30 -o samples/external/shapiro-destiny-israel-to-ukraine.txt
python3 tools/make-replay.py https://chomsky.info/1971xxxx \
    --words 1300 -o samples/external/chomsky-foucault-opening.txt
```

The two long benchmark clips are `samples/external/shapiro-destiny-35min.txt` and `chomsky-foucault-full.txt`.

### Scoring a map

`make score RUN=runs/<dir> REF=samples/reference/<clip>.md` compares the final map with a hand-written coarse reference tree (topics and main positions only), using Claude Opus 5.5 as judge. It writes `score.md` and `score.json`: reference topics and points covered, wrong nodes, duplicates, misplaced nodes, wordiness 1 to 5, node count. Points folded into another node count as partly covered. Judge results vary a few points between runs, so treat small differences as noise.

## Languages

A session is held in one language, chosen before it starts: for that session alone in **Session → Language** on the Mac and under **Listen** on the iPhone. It starts as the language of new sessions, which is in Settings on both apps. Once something has been said it is fixed, and it is saved with the session (`language` in `meta.json`; absent for English). Mixing languages in one session is not supported.

A language is data, not code. `SessionLanguage.tested` in `Language.swift` has one entry for each language, and the apps list only those: English, Chinese (Mandarin, `zh-CN`), French (`fr-FR`), German (`de-DE`), Japanese (`ja-JP`), Korean (`ko-KR`) and Spanish (`es-ES`). Each is heard as its main region speaks it; another region would be one more entry. The list is kept short so that every language on it can be checked. Every picker (Settings on both apps, the one for a single session, the import sheet) reads the same list through `LanguageChoices`, which leaves out a language the device's recognizer has no locale for (`ModelSetup.supportedLanguages`). `theseus languages` prints the list, which speech models are installed and which the system is keeping. An entry sets:

- **The recognizer's locale.** Apple's on-device recognizer listens in it, and its model downloads the first time. The system keeps the speech models of at most five locales for an app (`AssetInventory.maximumReservedLocales`) and refuses a sixth with "Too many allocated locales", so `ModelSetup.makeRoom` gives one back first: never the one about to be used, and English last.
- **What Claude writes in.** The prompts stay in English. For any other language `Prompts.inLanguage` adds one paragraph to each system prompt: write what people read in that language, keep ids and fixed values as they are, read a length in words as about the same reading length, and watch for the same kinds of mishearing. English prompts are sent exactly as before.
- **Words of another language.** People drop English terms and names into Chinese speech. The recognizer listens for one language, so they arrive spelled by sound ("Qbernete", "ChatGPE"), in characters that sound alike, or not at all. The same paragraph tells the models to restore a term only when the talk around it makes clear which it is, and to build nothing on a word they can't identify. Apple's recognizer takes no vocabulary: contextual strings change nothing in what it writes (tested with 29 terms), and the dictation recognizer, which does take a custom language model, hears Chinese far worse.
- **The wording on the session's content.** A card's kind and verdict, the tags on the map, the topic list and the headings of the recap are shown in the session's language, not the system's. Every such string is a case of `SessionText` (`SessionText.swift`), with its English there and one table per other language in `SessionText.wording`, keyed by the language's id (Chinese in `SessionText.swift`, the others in `WordingEuropean.swift` and `WordingEastAsian.swift`); a string a table leaves out is shown in English. Quotation marks are wording too (`.quoted`, through `language.quoted(_:)`: « », „“, 「」), and a number with decimals is written with the language's decimal mark ("environ 0,09 $"). Views read the language from the environment (`\.sessionLanguage`, set where a session's content begins) and ask it for the wording: `language[.agreed]`, `language.text(.sources, 3)`. Only what is drawn changes. What is saved and what the models are told stay in English (a card's `kind`, the map's "Discussion" root, the "No reliable answer found" card, "Speaker 2"), and `SessionLanguage.shown` swaps the words in on screen, so the engine reads a session the same whatever its language. The one exception is the card for something not found in a project's earlier sessions: its sentences have counts and titles in them, so it is saved in the session's language. An answer on a project's page has no session, so it goes by the language of the question (`SessionLanguage.of`). Menus, toolbars, Settings, the status line and how-to hints are not session content and stay in English.
- **`experimental`**, for a language that works on test recordings and hasn't been tried in enough real conversations. The pickers then list it as "Chinese (Mandarin), experimental".
- **Four extras that only English has**, as flags: "Hey Theseus" (`wakePhrase`), the phrases of doubt that bring a check forward (`doubtPhrases`), the "numbers don't add up" notes (`sumNotes`), and showing the card of an earlier session of the project for a claim that is settled (`tellsSettled`). A new language starts with all four off. Ask works by key, button or typing in every language.

Everything else goes by the script the text is written in, with no list of languages:

| Rule | Where | What it does |
|---|---|---|
| Words | `String.wordCount` | Pieces between spaces; a stretch of writing without spaces (Chinese, Japanese, Thai) is counted with Apple's tokenizer. Every word limit and pacing threshold uses it, so English counts are what they were. |
| Lengths | `String.columns`, `isLabel` | A wide character counts two, so a two-character label and a six-character question are long enough. |
| Sentences | `Transcriber.sentenceEnd` | Any mark Unicode calls a sentence end, with the guards for "2.5" and "U.S." kept. |
| Joining | `Words.join`, `Words.tidy` | No space between stretches of writing that takes none, and none before a number or a comma inside it. Korean is written with spaces and keeps them, although its characters are wide (`joinsUnspaced`). |
| Quotes in notes | `ReasoningRules.words`, `quoteMarks` | Character by character where there are no spaces, with Traditional folded to Simplified and full-width forms to half-width. The quotation marks of every offered language are taken off a quote before it is looked for. |
| Speaker names in a transcript file | `ReplayText.label` | A line that starts with a name and a colon names its speaker. A name starts with a capital, or with a letter of a script that has none (민수:, 健太：). |
| Long results | `Transcriber.longResult` | In English the recognizer finalizes sentence by sentence. In every other language tried it hands over 12 to 20 seconds at once, often with two speakers in it (in Chinese with few full stops as well). A result of 10 s or more is cut at its pauses and becomes one line for each speaker's turn, straight away. English alone leaves this off (`cutsLongResults`), so its lines are made as they were before there were other languages. |
| A result's opening mark | `Transcriber.openingMarks` | Live, the French, German and Spanish recognizers put the full stop that ends one result at the start of the next (". Aber Island ist klein"). It closes the text still waiting, or is left out when that has already become a line, so no line starts with it. A mark the language opens a sentence with (¿, ¡, «, „) stays. English results are not passed through this. |

**To add a language**, add its entry to `SessionLanguage.tested` and its table of wording to `SessionText.wording`, and test it. `AddedLanguagesTests` then checks that the table has every string, is in its own script and keeps its placeholders. None of this needs new code unless a test shows a rule above is wrong for it.

1. Write a made-up discussion in it, like `samples/sample-discussion-zh.txt`: checkable claims (one of them false), a tangent, two `[ask]` questions and speaker names.
2. Read it aloud and see what the recognizer makes of it (free). The first run downloads the model.
   ```bash
   tools/read-aloud.sh samples/sample-discussion-zh.txt samples/external/audio/sample-zh.wav
   .build/debug/Theseus transcribe samples/external/audio/sample-zh.wav --language zh --speakers
   ```
   Check the spacing, the punctuation, how long the lines are and whether speakers land on the right turns.
3. Replay the text and read the cards, map and summaries: `make replay FILE=samples/sample-discussion-zh.txt OUT=runs/zh ARGS="--language zh"` (add `--proactivity eager` for reasoning notes, `--profile short` for the phone's settings).
4. Run the audio through the app's live path and look at the frames: `open "$(tools/build-label.sh path)" --args --env-file "$PWD/.env" --library <dir> --input-file <wav> --record-frames <dir> -sessionLanguage zh-Hans --listen` (`--listen` last, or the app opens no window). On the phone: `IOS_ARGS="-sessionLanguage zh-Hans" make test-ios FILE=samples/sample-discussion-zh.txt`.
5. Read-aloud speech is far cleaner than talk in a room, and the Mac's voices say English words inside another language their own way. Before the language is offered, someone who speaks it records a real conversation and reads the cards.

**What has been run for each language.** English and Chinese went through every step above, and English through real conversations. For the five newer ones, the made-up four-day-week discussion was read aloud by the Mac's voices and run through the recognizer, and the same text was replayed for the cards:

| Language | Characters right, two voices | One voice | One voice, live settings | Wait for a line, live | Replay, cards read | Screens on both apps |
|---|---|---|---|---|---|---|
| French | 94.8% | 99.2% | 98.2% | about 17 s | yes | yes |
| German | 91.7% | 99.8% | 99.6% | about 19 s | yes | yes |
| Japanese | 97.0% | not run | 98.2% (two voices) | about 15 s | yes | yes |
| Korean | 90.4% | 97.5% | 98.0% | about 14 s | yes | yes |
| Spanish | 97.1% | 99.4% | 99.4% | about 18 s | yes, in two parts: lines 1 to 7 and the typed question; 3 cards, all right | yes, with a session written by hand |

How to read it:

- **Two voices** is the prepared audio (`tools/read-aloud.sh` with the language's own voice and the "Eddy" voice), through `theseus transcribe`, which is the path an import takes. Nearly all the errors are in Eddy's turns, so the same text was read again by the first voice alone (**one voice**). The one-voice numbers say what the recognizer does with clear speech; neither says how it hears people in a room.
- **Live settings** are the recognizer options a live session uses (results as fast as possible). They cost a little accuracy in French and none elsewhere.
- **Wait for a line** is how long the first word of a result had waited when the result arrived, with the audio fed at real speed: the middle value, with the longest between 19 and 25 s. All five hand text over in long stretches like Chinese, not sentence by sentence like English, and all five punctuate it. Nearly every result is 10 s or longer, so the long-results rule above makes the lines. The grey text of the line being said keeps up with the voice in every language.
- Korean is scored by characters: its word score (88% with one voice) mostly counts spaces put in other places.

Known: in Spanish a year followed by "un" or "una" can come out as another number ("desde el año 2000 una semana" was heard as "200", "2001" and "200000" in four runs); the models read it in context, and the card on that line was right. The sentence rule guards "2.5" and "U.S." but not a German date or abbreviation ("am 3. Mai", "z. B."), which may end a line early if the recognizer writes them that way; the samples have none. The Spanish replay was stopped by its spending cap after line 7; the typed question was replayed on its own afterwards, and lines 9 to 11 were not. None of the five has been heard in a real conversation, on an iPhone, or in a project or an import.

**The five-model limit, as run.** With five models kept, asking for a sixth through `theseus transcribe` and through a live session of the app gave one back first each of the five times it was needed, and never English's; without that step the system answers "Too many allocated locales, 5 maximum". A session in a language whose model had been given back started in about a second, because the system had not yet deleted the files. When it has, the model downloads again (330 to 380 MB): the Mac's status line says "Starting…" until it is there, and the iPhone shows its "Getting ready" progress bar. That longer case was not run.

**Not in other languages yet:** podcast mode's Suggest Edits and Chapters (they transcribe the recording in English). A session's automatic title ("Discussion 2026-12-25…", until the map has a central question) and the session lists stay in English, like the rest of the app around a session.

## How it works

```
Mic ─► SpeechAnalyzer (on-device) ─────────► utterance on each ~1.3 s pause
                                                   │
             ┌─────────────────────────────────────┼───────────────────────────┐
             ▼                                     ▼                           ▼
  "Hey Theseus …" / hotkey / typed     proactive check (paced, budgeted)  argument map
  → direct question                    Haiku: "is there one checkable     router → live edits → topic
  Opus + web search → cards             claim worth a card?" → if yes,    merger → global tidy (Haiku)
                                        Opus + web search → card
```

- **Claude API:** called directly over HTTPS in `ClaudeClient.swift` (there is no official Swift SDK). Research uses the server-side web search tool, capped at 2 searches per proactive card and 3 per direct question (1 and 2 on the phone; a question of general knowledge is answered without one), plus a strict client tool, `show_cards`, so cards always come back in one shape. The map uses structured outputs. The refusal fallback beta is on for questions you ask; if the account rejects it, the client drops it for the rest of the run. Unprompted checks and reasoning notes don't use it, since only the card model's own judgement is shown: a claim it declines gives no card and isn't picked again. Requests time out after 300 s; research calls are not retried after a timeout.
- **Memory:** every call gets the session transcript, the cards already shown and the relevant part of the map. The older transcript goes out in fixed 40-line blocks with a cache breakpoint on the last full one, so each call reads it from the prompt cache. That cache lasts 5 minutes from its last use, so when no card has been checked for a while the session refreshes it (`CacheKeepAlive`, about half a cent each, for up to half an hour); nothing is refreshed while listening is paused. Triage also sees the last 20 claims that were looked up without giving a card, so it doesn't pick them again. Cost is priced per call (Haiku's rate rises for prompts over 100K tokens) and saved in `usage.json`.
- **Sources are checked:** each card's URLs are compared with what web search actually returned in that turn, and the others are dropped. A card with no searched source is low confidence, and an unprompted one is not shown; neither is an unprompted "disputed" card without high confidence.
- **Recovery:** each transcript line is appended to disk as it arrives, and cards, map and `summary.json` are saved after every change. A `cards.json` or `map.json` that can't be read is kept as `*.bad` and reported, never overwritten; a failed save shows in the status line. API failures never stop listening; rate limits and auth errors back off for 30 or 60 s. If the audio input changes (a headset, another default mic), the microphone restarts on its own.

The map and card design is in [docs/design.md](docs/design.md).

## Code layout

`Sources/TheseusCore/` is the engine, shared by the Mac and iPhone apps (no AppKit or UIKit). `Sources/SharedUI/` is SwiftUI shared by both (the map canvas, the parts of a card, colours and spacing). `Sources/Theseus/` is the Mac app and CLI; `iOS/App/` is the iPhone app.

| File | What it does |
|---|---|
| `Session.swift` | Scheduler, wake phrase, hedge detection, calls, cards, persistence. **Tunables are at the top.** |
| `PromptText.swift`, `Prompts.swift` | All prompt text, the `show_cards` tool and the map schemas. **Edit these to change behaviour.** Claude fills in a schema's fields in the order of its `required` list (`RequestJSON` in `ClaudeClient.swift`), so keep a card's `sources` last. |
| `Reasoning.swift` | Reasoning notes: the type, the rules that drop a note, the prompts and schema. |
| `MapEngine.swift` | Applies map edits, merges, splits, folds and aliases. |
| `Outline.swift` | The topics taken from the outline before anyone has spoken. |
| `Models.swift` | Data types, what each card level checks, map limits. |
| `ModelProvider.swift` | Model choice, engine settings, the Mac and short-chat profiles (`EngineProfile`), pricing, `.env` loading. |
| `CallLog.swift` | One line per model call in `calls.jsonl`: step, tokens, time, cost and outcome. |
| `ClaudeClient.swift` | Claude HTTP client: search, cards, JSON output, caching, retries, credentials. |
| `Transcriber.swift` | Mic and audio files through SpeechAnalyzer, one recognizer per mic channel, utterance and sentence splitting, audio replay. |
| `Recording.swift` | A finished audio file to lines: words and voices side by side, a new line wherever the voice changes. |
| `Import.swift` | `ImportRunner`: a recording to a finished session, with stop, resume and retries. Its tunables are at the top. |
| `ImportQueue.swift` (Mac) | The recordings to import, one at a time, saved as `imports.json` in the library. Only one copy of Theseus imports (`.imports.lock`). |
| `ImportModel.swift`, `ImportViews.swift`, `ImportSteps.swift` (Mac) | How files come in and sessions open, with the notification; the sheet, the box in the sidebar and its list; the steps for test launches. |
| `Language.swift` | The languages a session can be held in (`SessionLanguage`), and the rules that count, cut and join text in any script. |
| `SessionText.swift` | The fixed wording on a session's content (card kinds, verdicts, map tags, recap headings), in English and in each other language. |
| `Speakers.swift` | On-device speaker labels for a shared mic (FluidAudio Sortformer). |
| `CLI.swift`, `MapScore.swift` | `replay`, `transcribe`, `episode`, `suggest-edits`, `chapters` and `score` commands. |
| `Recap.swift` | Session list entries and the recap. |
| `ModelSetup.swift` | Downloads the speech and speaker-label models, with progress. |
| `SessionFile.swift` | The `.theseus` file that moves a session between devices: format, export, and saving a received one. |
| `Shared.swift` | Keychain, `.env`-style replay text parsing and small helpers. |
| `LibraryView.swift` | Session sidebar and recap sheet. |
| `Project.swift` | Projects, the index of their sessions, and moments (a line in an earlier session). No model calls. |
| `ProjectMemory.swift` | Asking about earlier sessions: the lookup, the answer, its rules and prompts. |
| `ProjectFiling.swift` | Connecting a finished session to the earlier ones: links, themes, and the checks on each. |
| `WholeSentences.swift` | A saved quote as it is shown: the whole sentences it is part of. |
| `ProjectThemes.swift` | A theme's page, put together from the links; where it stands, which Opus writes; and when filing runs (`ProjectFiler`). |
| `AlsoIn.swift` | Which topics of a session's map other sessions of its project discuss too. |
| `EarlierChecks.swift` | Help from earlier sessions while people talk: when a claim a card settled needs no new check, and the questions left open. No model calls. |
| `RecapConnections.swift` | What a session came back to, for its recap, and which kinds of connection people see. |
| `ProjectModel.swift`, `ProjectView.swift`, `ProjectThemesView.swift`, `RecapConnectionsBox.swift` | Mac: projects in the app's state, the project page, its themes, the recap's connections, its sheets and menus, and the moment buttons. |
| `ProjectCommands.swift` | The `project` command. |
| `ArgumentMapView.swift` (Mac), `SharedUI/MapCanvas.swift` | The map panel and node inspector; the tree layout, collapse rules and pan/zoom canvas shared with the phone. |
| `SharedUI/ReasoningViews.swift` | The reasoning note and its map badge, and the merged card and note column, for both apps. |
| `iOS/App/` | The iPhone app: Home and library, Live, recap and session detail, Settings, audio session and the debug replay input. |
| `RootView.swift`, `CardsView.swift`, `TranscriptPanel.swift`, `TheseusApp.swift` | Window, toolbar, cards, transcript, Settings, menus. |
| `BuildInfo.swift` | The branch, commit and build date in the About window. |
| `TestLaunch.swift` | How the app behaves when a script runs it (`--record-frames`). |
| `EpisodeRecorder.swift`, `MicrophoneTap.swift` | Podcast mode: saves the microphone to the session's `audio/` folder, apart from `Transcriber`. It reads the device through Core Audio, because a second `AVAudioEngine` beside the transcriber's keeps being stopped. |
| `EpisodeAudio.swift` | Where a session's takes are kept. |
| `EpisodeSource.swift`, `EpisodeLoudness.swift` | Joins the takes, steps over the stretches that are cut, evens out the loudness of what is left (−16 LUFS, as podcast apps expect) and writes the M4A. |
| `EpisodeEdits.swift` | Suggest Edits: the prompt and schema (`EditFinder`), the rules that check each answer against the transcript (`EditRules`), where a cut's edges go (`EpisodeQuiet`), and the file that keeps suggestions with the session. **Tunables are at the top of `EditRules` and `EpisodeQuiet`.** |
| `EpisodeEditor.swift`, `EpisodeExportView.swift` | The Export Episode sheet: playback, trimming, suggested edits, saving. |
| `EpisodeChapters.swift`, `EpisodeChaptersView.swift` | Chapters: which topic each line was on (`TopicVisits`), where those lines are in the recording (`WordMatch`), the list for the episode as it is trimmed and cut (`ChapterPlan`, **tunables at its top**), and the sheet. No model calls. |
| `Support.swift` | The Mac's global hotkey. |
| `Tests/TheseusTests/` | Offline unit tests (`make test`). |

## Developer-only UI

Hidden from users unless **Settings → Show developer tools** is on (it is off by default):

- The **Developer** menu: open run folder, replay transcript or audio file, replay speed, estimated cost, reveal session folder.
- The model fields in **Settings → Developer**.
- The field under the transcript that types a line as if it were spoken.
