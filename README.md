<p align="center">
  <img src="docs/images/app-icon.png" alt="Theseus logo" width="128">
</p>
<h1 align="center">Theseus</h1>

Theseus listens to a live discussion and works backstage. It does three things:

- **Evidence cards:** short research cards that check claims, give the real numbers and say what the research shows. Every card links its sources, and a card says so when the evidence is mixed or thin.
- **Argument map:** a live tree rooted at the central question. It shows the topics, each side's main points, what is agreed, contested or still open, and where the talk is now.
- **Reasoning notes:** a short note when a step in someone's argument doesn't follow, such as a false choice, a contradiction or numbers that don't add up. A note is a suggestion and can be dismissed.

The Mac app is for long debates and podcasts, with the map on screen. The iPhone app is for short chats, with cards first. Both run the same engine, save every session with a one-screen recap, and can hand a session to each other with AirDrop.

**On the Mac:** evidence cards on the left, the live argument map on the right.

![Theseus on the Mac: cards arrive on the left while the map grows on the right](docs/images/mac-demo.gif)

*Ten minutes of a saved debate, played back at 24 times its speed. The map adds each point as it is argued, the blue outline follows what is being discussed, and an earlier topic folds away when the talk moves on.*

**On the iPhone:** home, a live chat, and a saved chat's recap, map and cards.

![Theseus on the iPhone](docs/images/iphone.png)

## Modes

You choose the "effort level" of Theseus. The map runs on every level, and you can ask it a question on any of them.

| Level | What Theseus does on its own |
|---|---|
| **Off** | Nothing. It only answers what you ask. |
| **Quiet** | Lists the claims worth checking. You press **Check** on the ones you want. |
| **Balanced** (default) | Checks up to 3 claims in any 10 minutes and lists the rest. |
| **Eager** (Mac only) | Checks nearly every claim and adds reasoning notes. |

**Podcast mode** (Mac only, off by default) also records the session's audio, so you can export it as an episode afterwards: trimmed, set to the loudness podcast apps expect, and with the false starts cut if you want. See [Podcast mode](#podcast-mode).

## Download

Each version is on the [Releases page](https://github.com/supreme-gg-gg/Theseus/releases/latest):

- **Mac** (macOS 27, Apple silicon): download `Theseus-<version>-mac.dmg`, open it and drag Theseus to Applications. If macOS says it can't check the app, see the release notes for the one-time step.
- **iPhone** (iOS 27): `Theseus-<version>-iphone-unsigned.ipa` is installed with a sideloading tool such as AltStore, SideStore or Sideloadly, using your own Apple ID.

Then add your Claude API key in the app's Settings. Theseus is English only for now.

## Get started on the Mac

To build from source you need macOS 27, Xcode 27 (or its Command Line Tools: `xcode-select --install`) and a Claude API key.

```bash
make run
```

This builds `build/Theseus.app` and opens it. Then:

1. **Add your API key.** Open **Theseus → Settings… (⌘,)**, paste the key and click **Save and Test**. An `ant auth login` sign-in or `ANTHROPIC_API_KEY` in the environment also work.
2. **Press Listen.** macOS asks for Microphone access the first time. Speech-to-text runs on your Mac, and the first run downloads Apple's English speech model.
3. **Optionally paste an outline** with the **Outline** button. It sets the central question and makes the off-track judgement sharper.

To try it without talking, turn on **Show developer tools** in Settings, then open **Developer → Replay Transcript File…** and pick `samples/sample-discussion.txt`.

## Get started on the iPhone

You need an iPhone on iOS 27, a Mac with Xcode 27, and a Claude API key. The app isn't on the App Store: build it onto your own phone as below, or sideload the download above.

1. Open `iOS/Theseus.xcodeproj` in Xcode, pick your team under **Signing & Capabilities**, choose your iPhone and press Run. Later installs need only `make ios-device` with the phone on a cable. The first time, turn on **Developer Mode** on the phone (Settings → Privacy & Security).
2. On the phone, open **Settings** in the app, paste your key and tap **Save and Test**. It stays in the phone's Keychain.
3. Tap **Listen**. The first time, the app downloads Apple's speech model and the speaker-label model (a progress bar shows), and iOS asks for the microphone.

Keep the phone unlocked during a chat. With the screen locked it keeps transcribing, but cards and the map wait until you unlock it. If you switch to another app, cards arrive as notifications.

## Using it on the Mac

| | |
|---|---|
| **Cards** | Theseus looks for checkable claims every 15 to 20 seconds while people talk. A card usually arrives 10 to 40 seconds after the claim, with a verdict (supported, mixed, disputed) and its sources. Hide a card you don't need; **All Cards** brings it back. |
| **Card frequency** | The menu beside **Cards** changes the [level](#modes) at any time. Claims that weren't checked are listed under **Worth Checking**; press **Check** on one to look it up. |
| **Ask Theseus** | Hold **⌃⌥Space** while you speak and let go to send, say "Hey Theseus, …", or type in the field under the cards (**⌘K**). |
| **Map** | It builds itself as you talk. A new topic shows within about 15 seconds, and a point about half a minute after it is argued. A blue outline marks what is being discussed, and other topics fold to `+N`. Click a point for its summary, the line it came from and its card; a small symbol marks the points that have a card. Drag to pan, pinch to zoom, **Zoom to Fit** (⌘0). |
| **Reasoning notes** | On **Eager** only. A purple note beside the cards names the step that doesn't follow and quotes it, and the point gets a purple mark on the map. Dismiss any you don't find useful, or turn notes off in Settings. |
| **Microphones** | Settings → Microphones. With one shared microphone, voices are told apart on your Mac as Speaker 1, Speaker 2, … (up to 4). With an audio interface, each person's microphone is transcribed on its own. Click a name in the transcript to rename it. |
| **Status** | The line under the cards shows what the microphone is doing, and "Researching" or "Answering" while a card may be on its way. |
| **End (⇧⌘E)** | Stops listening, tidies the map and shows the recap. Press it when you finish: quitting without it skips the final tidy. **Listen** continues the session later. |
| **Recap (⌘R)** | One screen per session: the central question, each topic with what was agreed, contested and open, and every checked claim. **Copy as Markdown** for notes. |
| **Past sessions** | The sidebar lists them by day. Search, click to reopen, right-click to rename or delete. |
| **Share** | In the recap, the Session menu, or by right-clicking a session: AirDrop the whole session to your iPhone or another Mac and continue it there. |
| **Podcast mode** | Off by default; turn it on in Settings. **Listen** becomes **Record**, and each session's audio is saved on your Mac to export as an episode. See [Podcast mode](#podcast-mode). |

Sessions are stored in `~/Documents/Theseus Sessions/`. Relaunching within 30 minutes of the last line carries on the same session. Otherwise a new one starts, and pressing Listen on a past session continues it.

## Podcast mode

Podcast mode (Mac only) turns a session into an episode you can upload. Turn it on in Settings; until then nothing about recording shows.

- **Record.** **Listen** becomes **Record**. The microphone is saved to the session's folder as you talk, beside the cards and the map, and it keeps recording if transcription or Claude fails. Pausing or changing microphone starts a new take, and the takes are joined when you export. The app's own sounds stay silent while recording.
- **Export Episode…** (Session menu, or right-click a session) opens the recording: listen back, trim the start and end, and save an M4A file. The waveform shows the episode as it will sound.
- **Even out loudness** (on to begin with) turns loud moments down and sets the whole episode to −16 LUFS, the level podcast apps expect. Someone who sits far from the microphone is not turned up on their own.
- **Suggest Edits** finds false starts: places where someone breaks off and starts the sentence again, or stumbles a sentence or two into a point and takes it again from the top. Each suggestion shows the words that would go and the words that follow. Press its play button to hear a few seconds around the join, and **Cut** to take it out; press Cut again to put it back. Nothing is cut until you press Cut. Suggested stretches are orange on the waveform and cut ones grey, and the episode length, playback and the exported file follow your cuts.
- **What it leaves alone.** Filler words, pauses, repetition for emphasis, corrections and tangents are part of the talk and are never suggested. When it isn't sure, it suggests nothing, so it misses some false starts, and two runs on the same recording can differ by a few small ones.
- **Listen before you cut.** A cut starts and ends in the quiet between words where there is any. Where people talk fast and the words run together, the edge comes from the speech recognizer's timing, which can be a syllable out.
- **What leaves your Mac.** The recording is transcribed on your Mac when you press Suggest Edits, and only that transcript is sent to Claude, once. The audio never leaves the Mac. The suggestions and your choices are kept with the session, so opening the sheet again doesn't ask Claude again.
- **The original is never changed.** Trimming, loudness and cuts apply to the exported copy. **Show Original in Finder** has the takes as recorded, for editing in another app.

## Using it on the iPhone

| | |
|---|---|
| **Live screen** | The current topic on top with its latest points (**Show All Points** opens the rest), cards newest first, then earlier topics. Cards stay on screen until the chat ends. **Pause** stops the microphone and the checking until **Resume**; **End** finishes the chat. |
| **Ask** | Hold the wide button while you speak and let go to send, say "Hey Theseus, …", or tap the keyboard button to type. |
| **Card frequency** | Settings: Off, Quiet or Balanced. **4 to Check** beside **Cards** takes you to the claims that haven't been checked. |
| **Past chats** | Home lists them by day, with search. Each opens on its recap, with Map, Cards and Transcript tabs; tap a speaker to rename them. |
| **Share, Continue** | **Share Session** sends the whole chat to your Mac with AirDrop. **Continue This Chat** picks up any saved chat, including one sent from the Mac. |
| **Interruptions** | A call or Siri pauses listening; it resumes by itself, or tap **Resume**. |

Chats are stored in the app's Documents folder (visible in the Files app).

## Privacy

- **Audio** is never sent to Claude. It isn't stored unless you turn on podcast mode on the Mac, which keeps recordings in the session's folder on that Mac. Sharing a session doesn't include them. Suggest Edits transcribes a recording on the Mac and sends only the transcript.
- **The transcript** is sent to Claude with each request. Transcripts are saved as plain text files: on the iPhone they show in the Files app and go into device backups.
- **Notifications:** on the iPhone, a card's text shows in a notification when another app is in front.

## Cost

Theseus uses your own Claude API key. Checking a claim on Claude Opus 5.5 is most of the bill, at about 7 cents a claim, mostly for the web search results it reads. The map and the claim spotting run on Claude Haiku 5.5 and cost about 30 cents an hour together on the Mac.

- **Quiet:** about $0.30 an hour, plus about 7 cents for each claim you check.
- **Balanced:** about $1.50 an hour, measured on a 54-minute debate, plus the claims you check yourself. An hour that uses every check it is allowed comes to about $1.75.
- **Eager (Mac):** about $2 to $3 an hour in a talk full of claims.
- **Suggest Edits (podcast mode):** about $0.20 for a 25-minute recording, each time you press it.
- **iPhone:** about $0.30 to $0.80 for a 20-minute chat. Unprompted cards stop at $2.50 in one chat; Ask and **Check** still work.

## Limits

- **Speaker labels are approximate**, and speech recognition can mishear names and numbers.
- **A verdict is the model's judgement.** Each card's links come from that card's own web search, but Theseus doesn't check that a page says what the card says. Open the sources for anything that matters.
- **English only.**

The full list is in the [design notes](docs/design.md#known-limitations).

## More

- [docs/](docs/README.md): start here to onboard. It covers [how it works, with diagrams](docs/architecture.md) and the [v1.0 release notes](docs/release-v1.0.md).
- [DEVELOPER.md](DEVELOPER.md): building both apps, testing, scoring, how it works, code layout.
- [docs/design.md](docs/design.md): argument map design, card behaviour defaults, known limitations.
- [AGENTS.md](AGENTS.md): rules and workflow for coding agents.
