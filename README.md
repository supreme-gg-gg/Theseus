# Theseus MVP (v0)

A native Mac app that listens to a live discussion and, in the background, does two things:

1. **Evidence**: shows short research cards that check claims, give the real numbers and bring in what the research says. Every card links its sources, and low-confidence findings are clearly marked.
2. **Systematic thinking**: builds a live **argument map**. This is one tree rooted at the central question. It holds threads of discussion, claims, the reasons for and against each claim, linked evidence, open questions and gaps. It also shows where the conversation **branched** and where it **drifted off track**.

Theseus never speaks. You can ask it directly by saying **"Hey Theseus, …"**, by pressing **⌃⌥Space** and then speaking, or by typing.

Everything podcast-specific from the original brief has been removed for this MVP: recording, takes, loudness, export and the episode catalog. The goal is only to test whether transcription + LLM + argument mapping + evidence cards works as an approach.

---

## Run it

**Requirements:** macOS 27, Xcode 27 (or its Command Line Tools: `xcode-select --install`), and a Claude API key (or a Gemini one).

```bash
bash build-app.sh          # builds build/Theseus.app
open build/Theseus.app
```

The first time you press **Start listening**, macOS asks for **Microphone** access. Speech-to-text runs on this Mac with Apple's SpeechAnalyzer; the first run downloads the English speech model. Because dev builds are signed ad hoc, macOS may ask again after a rebuild.

Use the build script instead of pressing Run in Xcode. The app needs its `Info.plist`, which holds the permission texts. `open Package.swift` is still fine for reading and editing the code in Xcode.

### Model and credentials

**Claude is the default** (Claude Opus 5.5, `claude-opus-5-5`). **Gemini** (`gemini-3.8-flash` by default) is the alternative: pick it in **Settings → Model → Provider**, or with `--provider gemini` on the command line. Both go through the same `ResearchModel` interface, so prompts, cards and the map work the same way.

Claude credentials (pick one):

- **`ant auth login`** (Claude Console sign-in, no key to copy): if the `ant` CLI is installed in `/opt/homebrew/bin`, `/usr/local/bin` or `~/.local/bin`, Theseus picks up the sign-in automatically.
- **API key in Settings:** open **Theseus → Settings… (⌘,)**, paste the key and click **Save to Keychain**. Settings also shows which credential is in use.
- **Environment variable:** launch the binary from Terminal so it inherits the variable:
  `ANTHROPIC_API_KEY=sk-ant-… build/Theseus.app/Contents/MacOS/Theseus`

- **A `.env` file** (command line only): `ANTHROPIC_API_KEY=...` in the folder you run from. The repo's `.gitignore` excludes it.

Gemini credentials: a key saved in Settings, or `GEMINI_API_KEY` in the environment or `.env`. Research cards need **Grounding with Google Search**, which a free-tier key may not have quota for.

---

## Automated testing from the command line

The app binary is also a command-line tool. It runs the real engine (same prompts, same scheduler, same cards and map) without the window, so a test run needs no clicking and can be driven by a script or a coding agent.

```bash
swift build                       # a debug build is fine for the CLI
B=.build/debug/Theseus

# Replay a text transcript (one utterance per line). Writes runs/<name>-<provider>-<time>/
$B replay samples/sample-discussion.txt

# Replay a recording: transcribed on-device first (about 1 s per minute of audio), then replayed
$B replay ~/Podcast/s1e03.m4a --proactivity eager

# Just transcribe a recording into a text replay file (+ .timed.jsonl with timestamps)
$B transcribe ~/Podcast/s1e03.m4a -o samples/external/s1e03.txt

$B help                           # all options
```

**Step mode (default).** Time is simulated: each line advances the session clock by how long it takes to say (about 150 words a minute, or the real timestamps for audio). After each line the scheduler runs, and the replay waits for every call that line triggered. Pacing rules (cooldowns, word counts, map interval) behave as in a live session, runs are comparable, and a run goes as fast as the model answers.

**Real-time mode** (`--speed 4`): the transcript plays at 4x and calls take their real time, so you can see whether cards arrive late.

Each run folder holds:
- `summary.md`: every card with its line, kind, verdict, confidence and sources; the final argument map as an outline with drift, evidence and branch points; call counts and timings; tokens; errors. **Start here.**
- `events.jsonl`: one JSON object per line, call start/end (with seconds and errors), card and map update, in order.
- `transcript.jsonl`, `cards.json`, `map.json`, `meta.json`: the session files, same as the app's.

**Look at a run in the app:** **Session → Open Run Folder… (⇧⌘O)** and pick a folder in `runs/`, or from Terminal:

```bash
open build/Theseus.app --args --open "$PWD/runs/shapiro-destiny"
```

The run opens as it ended: transcript, every card (none fade out), the argument map and its path. Nothing calls the model unless you add new lines.

Other useful flags: `--provider gemini`, `--model ...`, `--outline outline.md`, `--lines 20-60`, `--no-map` (cards only, faster). The exit code is 0 when every call succeeded and 3 when any failed. Run folders go to `runs/`, which git ignores.

---

## Try it without talking

Open **Session → Replay Transcript File…** and pick `samples/sample-discussion.txt`. That's a sprawling 31-line debate about car-free city centres. It has hedged claims, a "Hey Theseus" question, a tangent about e-scooters and an off-track lunch break. Each line is fed in as if spoken. Use the **⋯ menu → Replay speed** to speed it up.

**Public debates as test input.** `tools/make-replay.py` turns a public transcript page into a replay file (one utterance per line, speaker names dropped, long turns split like the live recognizer would). The output goes to `samples/external/`, which git ignores because the transcripts belong to their publishers:

```bash
# ~9 min: Shapiro vs Destiny (Lex Fridman #410), Israel-Palestine switching to Ukraine
python3 tools/make-replay.py https://lexfridman.com/ben-shapiro-destiny-debate-transcript \
    --start 01:08:30 --end 01:14:30 -o samples/external/shapiro-destiny-israel-to-ukraine.txt
# ~9 min: Chomsky vs Foucault (1971), opening on human nature
python3 tools/make-replay.py https://chomsky.info/1971xxxx \
    --words 1300 -o samples/external/chomsky-foucault-opening.txt
```

Other ways to test:
- **Session → Replay Audio File…** transcribes a past recording (e.g. a Season 1 episode) on this Mac, then plays it out at the replay speed (1x to 8x), keeping the recording’s own timing.
- Type lines into the box under the transcript, as if they were spoken.
- Paste your outline in **⋯ → Outline / agenda…**. It sets the central question and makes the off-track judgement much sharper.

Sessions are saved in `~/Documents/Theseus Sessions/<date time>/`: `transcript.jsonl`, `cards.json`, `map.json` and `meta.json`. Reopen one from **⋯ → Open recent**. The app also reopens the latest session on launch, so the map and memory carry across pauses and restarts.

---

## What's on screen

| Area | What it shows |
|---|---|
| **Top bar** | Start/pause listening with a mic level meter. Status lights for **Mic**, **Research**, **Answers** and **Map**: grey = not used yet, green = OK, blue = working, red = error. The last error is shown in red. If the mic hears sound but nothing has been transcribed for 20 s, the Mic light turns amber. Also the proactivity setting and the Ask box. |
| **Research (left)** | Up to 4 cards: pinned first, then newest. **YOU ASKED** cards, which answer a direct question, are tinted and show the question. **THESEUS NOTICED** cards are the ones it offered on its own. Low-confidence cards get a dashed orange border and say "verify". A source link that didn't come from a real web search gets a ⚠️. Pin or dismiss a card. **All cards** holds the history. |
| **Argument map (centre)** | The tree, plus a **PATH** strip showing the order the conversation moved through threads and claims. Click a node for its summary, the transcript line where it was first said and its linked evidence card. An unchecked claim also gets a **Check this claim now** button. Threads can be collapsed. **Hide off-track** removes digressions. Use zoom when the map gets big. |
| **Transcript (right)** | Numbered lines (L1, L2, …) with the live partial text in grey. Lines addressed to Theseus are highlighted. |

### Argument map design

The brief only says "mind map", so I used a standard argument-mapping structure adapted for live speech:

- **Central question** (root): taken from your outline if you give one, otherwise inferred and refined as the discussion goes.
- **Threads**: distinct lines of discussion, nested when one is a sub-discussion. There are at most 7 under the root. Related threads get grouped under a broader parent instead of piling up as siblings, which is how sprawl stays readable.
- **Claims**, with **For** (green) and **Against** (red) children. Rebuttals can nest under a for or against point.
- **Evidence** (purple): a research card attached to the claim it checks.
- **Open questions** (teal) and **gaps** (yellow, dashed): gaps are at most 3 important points nobody has raised yet, such as a missing counterargument or an unstated assumption.
- **Evidence badges** on claims: `?` checkable fact nobody has checked yet, `✓` supported, `✗` disputed, `±` mixed.
- **Drift:** each thread is *on track*, a *tangent* (dashed orange) or *off track* (faded grey, tagged). Off-topic talk is kept in off-track threads, not dropped, so you can see when and where it happened.
- **Branch points:** a dashed purple arrow runs from the node where the conversation diverged to the new thread it started.
- **NOW:** the node being discussed is outlined and tagged, and the view scrolls to it.

The map and the research feed each other. Claims marked `?` are offered to the research step as candidates to check. A card that checks a claim immediately turns its badge to ✓, ✗ or ±.

---

## How it works

```
Mic ─► SpeechAnalyzer (on-device) ─────────► utterance on each ~1.3 s pause
                                                   │
             ┌─────────────────────────────────────┼───────────────────────────┐
             ▼                                     ▼                           ▼
  "Hey Theseus …" / hotkey / typed     proactive check (paced)          argument map refresh
  → direct question                    "is one card worth it now?"      (every ≥25 s when new talk)
  model + web search → cards          model + web search → cards       model → JSON schema map
  (effort: medium)                     (effort: low)                    (effort: medium)
```

- **Gemini API** (`GeminiClient.swift`): Grounding with Google Search plus JSON output in the same cards schema. Gemini can't see result URLs, so the app attaches the pages Google Search actually returned (resolved from Google's redirect links) as the card's sources.
- **Claude API:** called directly over HTTPS (there is no official Swift SDK) in `ClaudeClient.swift`. Research calls use the server-side **web search** tool plus a strict client tool, `show_cards`, so cards always come back in a fixed shape. The map uses **structured outputs** (a JSON schema). The server-side **refusal fallback** beta is enabled: if a safety classifier declines a request, the API reruns it on a fallback model. If your account rejects that beta, the app drops it and retries automatically.
- **Memory:** every call gets the whole session transcript, so Theseus remembers the full discussion across pauses and restarts. It also gets the cards already shown, to avoid repeats, and the current map. The older part of the transcript is marked for **prompt caching**, so long sessions stay cheaper and faster.
- **Sources are checked:** each card's URLs are compared with the results the web search actually returned in that turn. A card with no searched source is forced to low confidence.
- **Recovery:** each transcript line is appended to disk as it arrives. API failures never stop listening. They show in the status bar, and rate limits or auth errors back off for 30 or 60 s.

### Files

| File | What it does |
|---|---|
| `Session.swift` | Scheduler, wake phrase, hedge detection, calls, cards, persistence. **Tunables are at the top.** |
| `PromptText.swift`, `Prompts.swift` | All prompt text, the `show_cards` tool and the map schema. **Edit these to iterate on behaviour.** |
| `ModelProvider.swift` | The `ResearchModel` interface, provider choice, engine settings, API keys. |
| `ClaudeClient.swift`, `GeminiClient.swift` | HTTP clients for each provider: search, cards, JSON output, retries. |
| `Transcriber.swift` | Mic and audio files through SpeechAnalyzer, utterance splitting, audio replay. |
| `CLI.swift` | `replay` and `transcribe` commands, events.jsonl and summary.md. |
| `ArgumentMapView.swift` | Tree layout and drawing, path strip, inspector, legend. |
| `CardsView.swift`, `RootView.swift`, `TranscriptPanel.swift` | The rest of the UI and Settings. |

---

## Defaults I chose for the brief's open questions

| Question | Default in this MVP | Where to change it |
|---|---|---|
| Cards on screen | 4 at once, pinned first then newest. Proactive cards fade after 90 s unless pinned. Answers to direct questions stay until dismissed. Pin, dismiss and history are all there. | Settings |
| How proactive | **Balanced**: at most one unprompted card per 45 s, and only after 40+ new words. **Quiet**: 120 s / 80 words. **Eager**: 20 s / 20 words. **Off**: direct questions only. A hedge like "don't quote me" or "I think it was" triggers a check within ~10 s. | Top bar picker; `Proactivity.pacing` in `Models.swift` |
| "Hey Theseus" false triggers | Only fires on *hey / hi / ok* + *Theseus* (plus common mishearings like "thesis"). If fewer than 3 words follow, Theseus waits 12 s for the question. The **⌃⌥Space hotkey is the reliable path**: press it, then speak. | `wake` regex in `Session.swift` |
| Crash recovery | Each transcript line is written to disk immediately, and cards and the map are saved after every change. Reopening the session restores everything. | n/a |

---

## Known limitations (what to watch for when you test)

These are the questions this v0 is meant to answer. Each item says what to look for.

1. **Latency.** A proactive card takes roughly 10–40 s after the claim: the pacing wait, then web search, then the model. A map refresh takes about 25 s plus the call. Watch whether cards still feel relevant by the time they land.
2. **Map stability on long, sprawling talks.** The model regenerates the whole map each time, with instructions to keep ids stable and stay under ~90 nodes. Watch for nodes jumping around, threads being merged wrongly, or detail being lost as it compacts. If this is the weak point, v1 should send incremental edits (add, move, merge) instead of a full map.
3. **Speech recognition.** Names, jargon and crosstalk get misheard. With one shared mic there are **no speaker labels**, so the map can't say *who* claimed what, and opposing views from different people are inferred from wording only. Apple's on-device SpeechAnalyzer is fast and good, but it still mishears names (“Graz” became “grass” in a test).
4. **Evidence quality.** The app checks that a cited URL came from the search, but not that the page actually supports the card. "Supported" or "disputed" is the model's judgement. The research step only runs about three searches per card, so contested scientific topics may come back as "mixed" or "low confidence" more often than you'd like. That is deliberate.
5. **Restraint.** Proactive cards are capped at one per check and paced, but whether they help or distract is exactly what to judge. Try Quiet versus Balanced.
6. **Cost.** By default all calls use Claude Opus 5.5. Prompt caching keeps the repeated transcript cheap, but the map refresh is the biggest cost because it writes the whole map each time. Check the token counter in the ⋯ menu, or the summary of a command-line run.
7. **English only, Mac only, one window.** Cards are not yet mirrored to phones.
8. **Build status:** builds cleanly (no errors or warnings) with Xcode 27 / Swift 6.4 on macOS 27. The Claude path is tested end to end from the command line. The Gemini path is untested, because the available key had no Google Search quota.
