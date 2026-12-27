# Theseus docs

Theseus listens to a live discussion and works backstage: it checks claims as **evidence cards** and keeps a live **argument map** of the topics and each side's points. There is a Mac app for long debates and podcasts and an iPhone app for short chats. Both run the same engine. The Mac app also groups sessions into projects, imports recordings, and records podcast episodes.

## Start here

| If you want to… | Read |
|---|---|
| See what Theseus does | [README](../README.md) |
| Install and use the apps | [User guide](user-guide.md) |
| See what is new in this release, and what it can't do yet | [Release notes: v1.2](release-v1.2.md) (earlier: [v1.0](release-v1.0.md)) |
| Understand how it works, with diagrams | [Architecture](architecture.md) |
| Know why the map and cards behave as they do, and the Mac and iPhone differences | [Design notes](design.md) |
| Build, test and change the code | [DEVELOPER.md](../DEVELOPER.md) |
| Work on it as a coding agent | [AGENTS.md](../AGENTS.md) |
| Make a release | [Releasing](releasing.md) |

## Onboarding in 15 minutes

1. **Run it.** `make run` builds and opens the Mac app. Add a Claude API key in Settings (⌘,), then open **Developer → Replay Transcript File…** and pick `samples/sample-discussion.txt` to watch cards and the map appear without talking.
2. **Read [Architecture](architecture.md).** It has one diagram per moving part: how a spoken line becomes a card or a map edit, the model calls, and the files a session writes.
3. **Find the knobs.** Prompts are in `Sources/TheseusCore/PromptText.swift` and `Prompts.swift`. Timing and limits are at the top of `Session.swift`, in `Models.swift`, and in `EngineProfile` (`ModelProvider.swift`) for the Mac and iPhone settings.
4. **Test a change.** `make test` costs nothing. `make test-replay` replays two transcripts through the real engine (about $0.30). The tiers are in [DEVELOPER.md](../DEVELOPER.md#testing).

## Three rules that shape everything

- **Card accuracy comes first.** It is the top quality goal, not a hard requirement: in a long discussion of 30 to 40 cards, one or two wrong ones is acceptable, and any trade against speed or cost is measured and justified. A card cites only sources from that turn's web search. When the evidence is weak, Theseus says so or shows no card at all.
- **Claude only.** Opus 5.5 writes the cards and Haiku 5.5 keeps the map, on both apps.
- **Cheap enough to leave on.** On Balanced, the default, the Mac stays under about $2 an hour of talk. The phone stops unprompted cards at $2.50 a chat.
