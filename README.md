<div align="center">
  <img src="docs/redesign/app-icon.png" alt="Theseus logo" width="128" style="display: block; margin: 0 auto;">
  <h1 align="center">Theseus</h1>
</div>

A Mac app that listens to a live discussion and works backstage. It never speaks. It does two things:

- **Evidence cards:** short research cards that check claims, give the real numbers and say what the research shows. Every card links its sources, and low-confidence findings are marked.
- **Argument map:** a live tree rooted at the central question. It shows the topics, each side's main points, what is agreed, contested or still open, and where the talk drifted.

Past sessions are saved automatically, and each has a one-screen recap.

![Theseus](docs/redesign/v0.3-screenshot.png)

## Get started

You need macOS 27, Xcode 27 (or its Command Line Tools: `xcode-select --install`) and a Claude API key.

```bash
make run
```

This builds `build/Theseus.app` and opens it. Then:

1. **Add your API key.** Open **Theseus → Settings… (⌘,)**, paste the key and click **Save to Keychain**. An `ant auth login` sign-in or `ANTHROPIC_API_KEY` in the environment also work.
2. **Press Listen.** macOS asks for Microphone access the first time. Speech-to-text runs on your Mac, and the first run downloads Apple's English speech model.
3. **Optionally paste an outline** with the **Outline** button. It sets the central question and makes the off-track judgement sharper.

To try it without talking, open **Developer → Replay Transcript File…** and pick `samples/sample-discussion.txt`.

## Using it

|                    |                                                                                                                                                             |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Ask Theseus**    | Say "Hey Theseus, …", press **⌃⌥Space** and speak, or type in the Ask box (**⌘K**).                                                                         |
| **Card frequency** | The picker in the toolbar: Off, Quiet, Balanced or Eager.                                                                                                   |
| **Map**            | Drag to pan, pinch to zoom, **Fit** to see it all. Other topics fold to `+N`; click to open. Click a node for its summary, line and card.                   |
| **Past sessions**  | The sidebar lists them by day. Search, click to reopen, right-click to rename or delete.                                                                    |
| **Recap (⌘R)**     | One screen per session: the central question, each topic with what was agreed, contested and open, and every checked claim. **Copy as Markdown** for notes. |

Sessions are stored in `~/Documents/Theseus Sessions/`.

**Cost:** about $0.60 to $2.30 per hour of talk with the map on, depending on how many claims get checked. Research on Claude Opus 5.5 is most of it. The map and triage on Claude Haiku 5.5 cost a few cents an hour.

## More

- [DEVELOPER.md](DEVELOPER.md): building, command-line testing, scoring, how it works, code layout.
- [docs/design.md](docs/design.md): argument map design, card behaviour defaults, known limitations.
- [AGENTS.md](AGENTS.md): rules and workflow for coding agents.
- Plan and next steps: [Theseus: where we are and what's next](https://claude.ai/artifact/Sft2okkET4Tnq3xKUtpShF). Product brief: [docs/redesign/product-brief.md](docs/redesign/product-brief.md).
