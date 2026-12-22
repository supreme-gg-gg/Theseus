<p align="center">
  <img src="docs/images/app-icon.png" alt="Theseus logo" width="128">
</p>
<h1 align="center">Theseus</h1>

A Mac and iPhone app that listens to a live discussion and works backstage. It does two things:

- **Evidence cards:** short research cards that check claims, give the real numbers and say what the research shows. Every card links its sources, and low-confidence findings are marked.
- **Argument map:** a live tree rooted at the central question. It shows the topics, each side's main points, what is agreed, contested or still open, and where the talk drifted.

Past sessions are saved automatically, and each has a one-screen recap. The Mac app is built for long debates and podcasts with the map on screen; the iPhone app is for short chats on the go, with cards first and a topic list (the full map is in each chat's recap). Both run the same engine.

**On the Mac:** evidence cards on the left, the live argument map on the right.

![Theseus on the Mac](docs/images/mac-demo.gif)

**On the iPhone:** home, a live chat, and a saved chat's recap, map and cards.

![Theseus on the iPhone](docs/images/iphone.png)

## Download

Each version is on the [Releases page](https://github.com/supreme-gg-gg/Theseus/releases/latest):

- **Mac** (macOS 27, Apple silicon): download `Theseus-<version>-mac.dmg`, open it and drag Theseus to Applications. If macOS says it can't check the app, see the release notes for the one-time step.
- **iPhone** (iOS 27): `Theseus-<version>-iphone-unsigned.ipa` is installed with a sideloading tool such as AltStore, SideStore or Sideloadly, using your own Apple ID.

Then add your Claude API key in the app's Settings, as below. To build from source instead, read on.

## Get started on the Mac

You need macOS 27, Xcode 27 (or its Command Line Tools: `xcode-select --install`) and a Claude API key.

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
3. Tap **Listen**. The first time, the app downloads Apple's speech model and the speaker-label model (a progress bar shows), and iOS asks for the microphone. Keep the phone unlocked during a chat: with the screen locked it keeps transcribing, but cards and the map pause until you unlock it. If you switch to another app, cards arrive as notifications.

## Using it on the Mac

|                    |                                                                                                                                                             |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Ask Theseus**    | Hold **⌃⌥Space** while you speak and let go to send, say "Hey Theseus, …", or type in the field under the cards (**⌘K**).                                                                         |
| **Card frequency** | The menu beside **Cards** (or in the Session menu). **Balanced** (default) checks up to 18 claims an hour on its own and lists the rest under **Worth Checking**; press **Check** on one to look it up. **Quiet** only lists them. **Eager** checks nearly everything and adds **reasoning notes**, which point out a step in an argument that doesn't follow. **Off** only answers questions you ask. |
| **Map**            | Drag to pan, pinch to zoom, **Zoom to Fit** (⌘0) to see it all. Other topics fold to `+N`; click to open. Click a node for its summary, line and card; a small symbol marks the ones with a card.                   |
| **Status**         | The line under the cards shows what the microphone is doing, and "Researching" or "Answering" while a card may be on its way. |
| **Past sessions**  | The sidebar lists them by day. Search, click to reopen, right-click to rename or delete.                                                                    |
| **End (⇧⌘E)**      | Stops listening, finishes the map and shows the recap. Listen continues the session later.                                                                  |
| **Recap (⌘R)**     | One screen per session: the central question, each topic with what was agreed, contested and open, and every checked claim. **Copy as Markdown** for notes. |
| **Share** | In the recap, the Session menu, or by right-clicking a session: AirDrop the whole session to your iPhone or another Mac and continue it there. |
| **Podcast mode** | Off by default; turn it on in Settings. **Listen** becomes **Record**, and each session's audio is saved on your Mac. Afterwards, **Export Episode…** in the recap or the Session menu lets you listen back, trim the start and end, even out the loudness, and save an M4A file to upload. The original recording is never changed. |

Sessions are stored in `~/Documents/Theseus Sessions/`. Relaunching within 30 minutes of the last line carries on the same session; otherwise a new one starts, and pressing Listen on a past session continues it.

## Using it on the iPhone

|                    |                                                                                                                                  |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| **Live screen**    | The current topic on top with its latest points (**Show All Points** opens the rest), cards newest first, then earlier topics. **Pause** stops the mic and the checking until **Resume**; **End** finishes the chat. |
| **Ask**            | Hold the wide button while you speak and let go to send, or tap the keyboard button to type.                                                                                |
| **Card frequency** | Settings: Off, Quiet or Balanced, as on the Mac. **4 to Check** beside **Cards** takes you to the claims that haven't been checked. |
| **Past chats**     | Home lists them by day, with search. Each opens on its recap, with Map, Cards and Transcript tabs; tap a speaker to rename them. |
| **Share, Continue** | **Share Session** sends the whole chat to your Mac with AirDrop. **Continue This Chat** picks up any saved chat, including one sent from the Mac. |
| **Interruptions**  | A call or Siri pauses listening; it resumes by itself, or tap **Resume**.                                                        |

Chats are stored in the app's Documents folder (visible in the Files app).

**Privacy:** audio is never sent to Claude, and it isn't stored unless you turn on podcast mode on the Mac, which keeps recordings in the session's folder on that Mac (sharing a session doesn't include them). Transcripts are plain text files: on the iPhone they show in the Files app and go into device backups. A card's text shows in a notification when another app is in front. The transcript is sent to Claude with each request.

## Cost

Research on Claude Opus 5.5 is most of the bill: about $0.06–0.07 per checked claim, mostly the web search results it reads. The map and triage on Claude Haiku 5.5 cost a few cents an hour.

- **Quiet:** about $0.15 an hour, plus about 7 to 9 cents for each claim you check.
- **Balanced:** about $1.10 to $1.20 an hour, measured on the 54-minute Shapiro debate, plus the claims you check yourself. An hour that uses all 18 checks comes to about $1.60.
- **Eager (Mac):** about $2 to $3 an hour in a talk full of claims.
- **iPhone:** unprompted cards stop at $2.50 in one chat; Ask and **Check** still work.

## More

- [docs/](docs/README.md): start here to onboard. It covers [how it works, with diagrams](docs/architecture.md) and the [v1.0 release notes](docs/release-v1.0.md).
- [DEVELOPER.md](DEVELOPER.md): building both apps, testing, scoring, how it works, code layout.
- [docs/design.md](docs/design.md): argument map design, card behaviour defaults, known limitations.
- [AGENTS.md](AGENTS.md): rules and workflow for coding agents.
- Plans and progress: [Mac tracker](https://claude.ai/artifact/Sft2okkET4Tnq3xKUtpShF), [design docs](https://claude.ai/artifact/AUN9qoqMQWJWocX7WDcZ2X), including the [iPhone design](https://claude.ai/artifact/AUN9qoqMQWJWocX7WDcZ2X#2ce457a2-6a10), and [iPhone tracker](https://claude.ai/artifact/453mmTjp68K56svAt63Nn7).
