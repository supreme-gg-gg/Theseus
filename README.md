<p align="center">
  <img src="docs/images/app-icon.png" alt="Theseus logo" width="128">
</p>
<h1 align="center">Theseus</h1>

<p align="center"><b>An AI co-host that listens to your discussion, checks the facts, and maps the argument as you talk.</b></p>

Good conversations lose the thread. Someone cites a number nobody can check, and an hour later no one remembers how you got here.

Theseus listens along on your Mac or iPhone. It brings up short cards with sources when a claim is worth checking, and keeps track of the topics you've covered. On the Mac, it also draws a live map of the argument. If you want something answered, just say "Hey Theseus". And if you're recording a podcast, the Mac app can record and export the episode too.

**On the Mac:** evidence cards on the left, the live argument map on the right.

![Theseus on the Mac: cards arrive on the left while the map grows on the right](docs/images/mac-demo.gif)

*Ten minutes of a saved debate, played back at 24 times its speed. The map adds each point as it is argued, the blue outline follows what is being discussed, and an earlier topic folds away when the talk moves on.*

**On the iPhone:** home, a live chat, and a saved chat's recap, map and cards.

![Theseus on the iPhone](docs/images/iphone.png)

## What it does

- **Evidence cards** check claims as you talk, with a verdict and links to the sources.
- **The argument map** shows the topics, each side's points, and what is agreed, contested or still open.
- **Reasoning notes** point out a step in an argument that doesn't follow, such as a false choice or a contradiction.
- **Ask** anything by saying "Hey Theseus", holding a key or button while you speak, or typing.
- **Projects** (Mac) group sessions, such as a podcast's episodes. Ask what was said in any of them and jump to the moment.
- **Import a recording** you already have (Mac only): drop an audio file on the window and get its transcript, map and a list of claims to check, in a fraction of its length.
- **Every session is saved** with a one-screen recap, and AirDrop moves it between your Mac and iPhone.

## Modes

You choose how much Theseus does on its own. The map runs on every level, and you can always ask it a question.

| Level | What Theseus does on its own |
|---|---|
| **Off** | Nothing. It only answers what you ask. |
| **Quiet** | Lists the claims worth checking. You press **Check** on the ones you want. |
| **Balanced** (default) | Checks up to 3 claims in any 10 minutes and lists the rest. |
| **Eager** (Mac only) | Checks nearly every claim and adds reasoning notes. |

## Podcast mode

Podcast mode records a session on the Mac and turns it into an episode you can upload. It is off until you turn it on in Settings.

- Press **Record** to start a session. Theseus listens as usual and saves the audio on your Mac, alongside the session's cards and map.
- After the session, **Export Episode…** lets you listen back, trim the start and end, and save an M4A file at the loudness podcast apps expect.
- **Suggest Edits** finds false starts. You can read each one in its sentence, hear it with and without the cut, and then cut it or leave it in.
- The audio never leaves your Mac. Suggest Edits sends only a transcript to Claude.
- The original recording is never changed.

![The Export Episode sheet on a made-up interview. Suggest Edits finds six false starts. One is played as recorded and with the cut, adjusted and cut, and the episode is saved.](docs/images/podcast-mode-demo.gif)

*Suggest Edits on a made-up interview: one false start is played as recorded and with the cut, adjusted, cut, and the episode is saved. The search and the playback are shown faster than they ran.*

The [user guide](docs/user-guide.md#podcast-mode) has the details.

## Get started

You need your own Claude API key. A session is in English or, as an experiment, in any other language Apple's speech recognition has on your device (Chinese, Japanese, Korean, Spanish, French, German, Italian, Portuguese, Hindi, Urdu and other languages of India).

- **Mac** (macOS 27, Apple silicon): download the `.dmg` from the [Releases page](https://github.com/supreme-gg-gg/Theseus/releases/latest), or run `make run` to build it with Xcode 27.
- **iPhone** (iOS 27): it isn't on the App Store. Sideload the `.ipa` from the same page, or build it from `iOS/Theseus.xcodeproj`.

Add your key in Settings and press **Listen**. The [user guide](docs/user-guide.md) has each step.

## Privacy and cost

- **Your audio is never sent to Claude.** Speech-to-text runs on your Mac or iPhone, and Claude gets only the text. Audio is saved only in podcast mode.
- **You pay for your own Claude use.** On Balanced, that's about $1.50 per hour of talk on the Mac, and $0.30 to $0.80 for a 20-minute chat on the iPhone.
- **A verdict is the model's judgement.** Open the sources for anything that matters.

More on [privacy](docs/user-guide.md#privacy), [cost](docs/user-guide.md#cost) and [limits](docs/user-guide.md#known-limits).

## Learn more

- [User guide](docs/user-guide.md): set up and use both apps.
- [Release notes for v1.0](docs/release-v1.0.md)
- [How it works](docs/architecture.md), with diagrams, and the [design notes](docs/design.md).
- [DEVELOPER.md](DEVELOPER.md): build, test and change the code. Coding agents start with [AGENTS.md](AGENTS.md).

## About the name

"Not without Theseus" is [an old Greek saying](https://lexundria.com/plut_thes/29/prr) about a hero who kept turning up to help in other people's adventures. It suits a good discussion too: someone has to check the facts and keep things moving.

Then there's the [Ship of Theseus](https://lexundria.com/plut_thes/23/prr), whose planks were replaced one by one until philosophers couldn't agree whether it was still the same ship. Theseus checks your claims, picks at your reasoning and answers your questions, and each time your idea gets a new plank. By the end of the night, is it still your idea? Your friend's? The AI's? Theseus can check a lot of things, but not that one.
