# How Theseus works

A short tour of the moving parts, one diagram each. For why things behave as they do, see the [design notes](design.md). For file-by-file detail, see [DEVELOPER.md](../DEVELOPER.md#code-layout).

## The pieces

```mermaid
flowchart LR
    subgraph Apps
        Mac["Mac app + CLI<br/>Sources/Theseus"]
        Phone["iPhone app<br/>iOS/App"]
    end
    subgraph Shared["Shared code"]
        UI["SharedUI<br/>map canvas"]
        Core["TheseusCore<br/>the engine"]
    end
    Mac --> UI
    Mac --> Core
    Phone --> Core
    Core --> Speech["Apple SpeechAnalyzer<br/>on device"]
    Core --> Diar["FluidAudio Sortformer<br/>speaker labels, on device"]
    Core --> API["Claude API<br/>Opus 5.5: cards<br/>Haiku 5.5: map and triage"]
    Core --> Disk[("Session folder<br/>on disk")]
```

- **TheseusCore** is the engine. It has no AppKit or UIKit, so both apps compile it as is. The apps differ only in their screens and in their `EngineProfile` (`.mac` or `.shortChat`): how often things run, how many searches, and the phone's cost ceiling.
- **Audio never leaves the device.** Speech-to-text and speaker labels run locally, and podcast mode's recordings stay in the session folder on the Mac. Only text goes to the Claude API. Suggest Edits is the same: the recording is transcribed again on the Mac, with a time for each word, and only that transcript is sent.

## From a spoken line to the screen

```mermaid
flowchart TD
    Mic["Mic, audio file or replay"] --> T["Transcriber<br/>a line on each ~1.3 s pause,<br/>or at a sentence end past ~30 words"]
    T --> S["Session.addUtterance"]
    S --> W{"Wake phrase, hotkey,<br/>held Ask or typed?"}
    W -- yes --> Ask["Direct question"]
    W -- no --> Line["Ordinary line, saved to transcript.jsonl"]
    Line --> Tick["Scheduler tick, every 2 s"]
    Tick --> P["Proactive check<br/>(paced and budgeted)"]
    Tick --> M["Map step<br/>(every ~20 s)"]
    Ask --> Cards["Cards"]
    P --> Cards
    M --> Map["Argument map"]
```

Every line goes into the transcript. A line that starts with "Hey Theseus", or is said while Ask is held (⌃⌥Space on the Mac, the Ask button on the iPhone), is a question. Everything else feeds the scheduler. The scheduler never blocks listening: if an API call fails, the app keeps transcribing and tries again later.

## How a card is made

```mermaid
sequenceDiagram
    participant S as Session
    participant H as Haiku (triage)
    participant O as Opus + web search
    participant R as Card rules
    S->>H: new lines, cards shown, map
    H-->>S: one checkable claim, or none
    alt a claim worth checking
        S->>O: transcript + claim (1–2 searches)
        O-->>S: show_cards(...) + the URLs search returned
        S->>R: check the card
        R-->>S: keep or drop
    end
```

The card rules in `Session.cards(from:…)` are the accuracy gate:

- A source is kept only if that turn's web search returned it. A card left with no source is marked low confidence.
- An unprompted card is dropped if it is low confidence, has no detail, or says "disputed" without high confidence. Only the card model writes one: if it declines, no other model steps in.
- An answer to a direct question always shows, marked "Couldn't verify: treat with care" when confidence is low, or "Answered without a web search" when it was general knowledge that Opus was sure of (`Card.unsearched`). If the search ran out before an answer, it shows "Couldn't finish this one".

Whether a picked claim is checked at once depends on the level (`Proactivity.checksNow`). On Quiet, and on Balanced once its 3 checks per 10 minutes are used, it goes to the **Worth Checking** list instead; pressing **Check** there runs the same check through the same rules (`Session.checkListed`).

A check's reply is limited to 3,000 tokens (`ClaudeClient.checkMaxTokens`). A normal one is under 1,000, but now and then one runs away until it hits the limit, and gives no card. Each Haiku step has its own limit for the same reason (`ReplyLimit`).

Asked questions skip triage. Opus answers settled general knowledge at once, without searching, and searches for anything else (up to 3 times on the Mac, 2 on the phone; `Prompts.directTask`). At most 2 run at once; the rest wait their turn.

## How the map keeps up

```mermaid
flowchart LR
    L["New lines"] --> R["Router<br/>same topic? earlier one?<br/>new topic? tangent?"]
    R --> E["Live edit<br/>only the routed topic,<br/>about one new node a minute"]
    E --> G["Topic merger<br/>folds detail, sets status,<br/>adds gaps, splits"]
    G --> T["Global tidy<br/>groups topics,<br/>fixes the central question"]
    T --> End["Final pass at End<br/>finishMap"]
```

All map calls are Haiku with structured outputs, so each reply is JSON in a fixed shape. On the Mac the router and the live edit are two calls (`EngineProfile.twoCallMap`): the router (`Session.findWhere`) runs about every 20 s and sees the last ~400 words, the active topic in full and other topics as one-line summaries. The live edit (`Session.addPoints`) runs once the words it hasn't read are 15 s old, and reads everything said on that topic since its last read, with its latest cards. On the iPhone one call (`Session.liveStep`) does both about every 20 s. Either way the prompt stays small however long the talk runs. Every change is logged with the node before and after in `map-edits.jsonl`.

The final pass runs when a chat ends: **End** on either app. On the Mac, a session left without End (New Session, or opening another) still gets it once, in the background.

## Importing a recording

`theseus import` turns a finished recording into an ordinary session (`Sources/TheseusCore/Import.swift`). A live map has to look right all the time; here only the end result counts, so the same model calls run in another order:

```mermaid
flowchart LR
    A["Audio file<br/>(only read)"] --> W["Words<br/>SpeechAnalyzer"]
    A --> V["Voices<br/>Sortformer"]
    W --> L["Lines<br/>cut where the voice changes"]
    V --> L
    L --> R["Router, in order<br/>finds the topics"]
    R --> P["Points<br/>topics side by side,<br/>each in order"]
    P --> Q["Last look<br/>a main point<br/>that was missed?"]
    Q --> G["Topic merger<br/>once per topic"]
    G --> T["Global tidy<br/>groups topics,<br/>sets the question"]
    L --> C["Triage<br/>lists claims to check"]
```

- **Lines** (`Recording.swift`): each word gets a voice first, and only then are lines cut, so two people never share one.
- **No scheduler:** `ImportRunner` decides what is read when. The wake phrase, cards, notes and searches have no part in it. The session is on Quiet and keeps the day it was recorded, also when a claim is checked later.
- **The last look:** a long topic is read a part at a time, and each part may only add about one point per minute, so a main position can fall between two parts. Once a topic is read, one more call sees all of it and may only add what is missing, five points at most.
- **Stop and resume:** `import.json` is written after every step, in one write, and holds how far each topic was read and the map as it was then. With `import-lines.jsonl` (the transcript with its real times) it is all a new process needs, so only calls that were still running are made again.
- **Pause:** the recognizer and the voices are fed only as fast as they read, so a pause stops them too, and no call is started.
- **Failed calls:** a lost connection or a busy server is waited out with growing pauses, and nothing is skipped. A missing or refused key, no credit, or a file with no speech stops the import with the reason.

**In the Mac app** (`ImportQueue.swift`) recordings wait in a queue and one is imported at a time, by the same `ImportRunner`:

```mermaid
stateDiagram-v2
    [*] --> Waiting: added
    Waiting --> Importing: its turn, and nobody is listening
    Importing --> Importing: Pause, or someone listens, then on again
    Importing --> Ready
    Importing --> Stopped: with the reason
    Stopped --> Waiting: Try Again
    Ready --> [*]: opened or removed
    Stopped --> [*]: removed, session to the Trash
```

- The queue is saved as `imports.json` in the library after every change, so a quit or a crash carries on at the same place at the next launch. A lock file keeps a second copy of the app from importing the same recordings.
- A pause, by you or because someone is listening, holds the whole queue. A problem with the account stops every recording that waits; any other problem stops only its own.
- While there is work, closing the last window doesn't quit the app. The Mac is kept from sleeping only while an import is really working.
- A session that is still being made can be opened but not recorded into, asked in or shared.
- The project chosen for a recording is kept in the queue (`ImportItem.project`). The session is put in it when the import finishes, just before the queue saves it as finished, so a quit in between only does it again. One that is in a project by then stays there, and one whose project was deleted is in none.

## Asking about earlier sessions

```mermaid
sequenceDiagram
    participant S as Session or project page
    participant H as Haiku
    participant D as Earlier sessions on disk
    participant O as Opus
    participant C as Code
    S->>H: the question + the project's whole index
    H-->>S: up to 6 topics to open, with lines
    S->>D: read those lines (3,000 words at most)
    S->>O: the question + the lines
    O-->>C: the answer, with quotes
    C-->>S: a card with a button for each quote found in a transcript
```

A project's index (`ProjectIndex`) is a few thousand words for a whole podcast: each session's title, date and people, and each topic with its summary, up to 10 points and the names its points mention. It is built from the maps in code, with no model call, so it can always be thrown away and built again. There is no vector search: Haiku reads the index whole.

- **What isn't on a map** is listed too. `ArgumentMap.unread` keeps the lines Claude declined or couldn't be reached for. The index shows how each such stretch starts, so it can still be opened, and "not found" says that part of a session couldn't be read.
- **On a project's page** (`ProjectAnswers`) the answer comes from those lines alone. During a session the same lines go with the question, and Opus answers from them or searches the web, whichever the question needs (`Session.lookUp`).
- **"Last time you argued…"** is noticed by triage, which already reads every new line, so listening for it is no extra call (`Session.remind`). It counts as one of the level's own checks, so on Quiet triage isn't asked for it and nothing is looked up, and a card that mostly repeats one already shown is dropped.
- **Earlier sessions stay out of the map and the fact checks**, or something said last month could show up as said today (`Session.ownCards`).

## Connecting sessions into themes

```mermaid
sequenceDiagram
    participant F as ProjectFiler
    participant H as Haiku
    participant O as Opus
    participant C as Code
    participant D as links.json, themes.json
    F->>H: the finished session's topics + the index of the earlier ones
    H-->>F: pairs that may be connected
    F->>O: the lines around both sides of each pair
    O-->>C: kind, subject and a quote from each side
    C-->>D: connections whose quotes are found, and themes grouped from them
    F->>O: for each changed theme, the quotes on its page
    O-->>D: where it stands
```

Filing (`Project.file`) runs after `Session.finish`, one session at a time and oldest first, and never while the app is listening. If it fails, the session stays waiting and is tried again the next time the project's page opens or a session ends. A session is filed again only when it has more lines than before. `ThemePage` builds a theme's page from the links on every read; text about where it stands counts only while the moments it was written from are still the ones on the page.

## The phone's live chat

```mermaid
stateDiagram-v2
    [*] --> Listening: Listen
    Listening --> Paused: Pause
    Paused --> Listening: Resume
    Listening --> Interrupted: a call or Siri
    Interrupted --> Listening: iOS allows, back in the app, or Resume
    Listening --> Ending: End
    Paused --> Ending: End
    Interrupted --> Ending: End
    Ending --> Recap: map finished, saved
    Recap --> [*]
```

While paused, the mic is off and the engine starts no checks or map steps, so nothing is spent. A question already asked is still answered. At End, a running check gets up to 20 s to land and a question up to 90 s, then the map gets its final pass and the recap opens. What didn't land in time isn't lost: the question leaves a card saying so, and the claim goes on the list.

## What a session saves

Each session is a folder: `~/Documents/Theseus Sessions/<id>/` on the Mac, and the app's Documents folder on the phone. Every file is written as the session goes, so a crash loses at most the line being spoken.

| File | What's in it |
|---|---|
| `meta.json` | Title, start time, outline, card frequency, speaker names, the project it is in, and the file's name if it was imported |
| `transcript.jsonl` | One line per utterance: time, text, speaker, and whether it was a question |
| `cards.json` | Every card, with its verdict, confidence, sources and the line it came from |
| `claims.json` | Claims left to check (Quiet, Balanced) and whether a check found no clear answer |
| `checks.json` | When Theseus last checked something on its own, and claims that gave no card, so a continued session still knows |
| `map.json` | The argument map, including folded nodes and aliases, and the lines that never got onto it |
| `map-edits.jsonl` | Every map change, with the node before and after |
| `usage.json` | Tokens and cost per model |
| `calls.jsonl` | One line per model call: step, model, tokens, seconds, cost, outcome, and why the rules dropped anything (`CallRecord`). Stays on the device it was made on |
| `imports.json` | In the library itself: the recordings to import, and what is ready and not opened yet |
| `import.json`, `import-lines.jsonl` | Only for an imported recording: how far the import is, and its lines with their times in the recording. Not part of a shared session |
| `summary.json` | The small entry the session list reads: title, length, card count, topics, cost |
| `audio/take-01.caf`, … | Mac, podcast mode only: the microphone as recorded, 24-bit, a new take after each pause or microphone change. Not part of a shared session |
| `audio/suggested-edits.json` | Mac, podcast mode only: what Suggest Edits found for these takes, which of them are cut, any edges that were moved, and what the call cost. Thrown away when the takes change. Not part of a shared session |
| `audio/words.json` | Mac, podcast mode only: the recording's words with their times and the recognizer's confidence, for the Export Episode waveform and the chapters. Made on the Mac and never sent. Thrown away when the takes change |
| `audio/chapters.json` | Mac, podcast mode only: chapter titles that were changed and chapters that were removed. Thrown away when the takes change. Not part of a shared session |

The recap is built from these files with no model call. A file that can't be read is renamed `*.bad` and reported, never overwritten. CLI runs (`make replay`) also write `events.jsonl` and `summary.md` for tests.

A project is a folder too, next to the sessions: `~/Documents/Theseus Projects/<id>/`. It points at sessions by id and holds no copy of them.

| File | What's in it |
|---|---|
| `project.json` | Name, whether it is a podcast, and the sessions and topics it doesn't remember |
| `index.json` | What it remembers of each session. Rebuilt when a session changes |
| `answers.json` | Questions asked on its page, with their answers |
| `links.json` | Connections between two moments in different sessions, including removed ones, so they stay removed |
| `themes.json` | Themes: a name, the topics in it, where it stands and the moments that was written from; and which sessions are filed, with their line counts, and the version that made the connections: a newer one compares the sessions again |
| `usage.json`, `calls.jsonl` | Cost and model calls of those questions, as for a session. Filing is charged to the session that was filed |

## Cost and credentials

- **Cost** is priced per response from the token counts and saved in `usage.json`. Most of the transcript is read from the prompt cache: older lines go out in fixed 40-line blocks that only change when a new block fills. Through a quiet stretch the session refreshes that cache just before it lapses, because loading it again costs about 25 times as much.
- **The API key** is kept in the Keychain on both apps (Settings). The CLI reads `ANTHROPIC_API_KEY` from `./.env` or the environment and never touches the Keychain.
