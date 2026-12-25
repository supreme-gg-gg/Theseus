# Notes for coding agents

Theseus is a native SwiftUI Mac app (SwiftPM, macOS 27) and an iPhone app (`iOS/Theseus.xcodeproj`, iOS 27) that listen to a discussion and shows research cards and a live argument map. Read [README.md](README.md) for what it does, [docs/user-guide.md](docs/user-guide.md) for how each app is used, [DEVELOPER.md](DEVELOPER.md) for building, testing and the code layout, [docs/design.md](docs/design.md) for the map and card design, and [docs/architecture.md](docs/architecture.md) for diagrams of how the pieces fit.

## Workflow

- Build with `make build` (compile only) or `make app` (app bundle) for the Mac, `make ios` for the iPhone app. Don't use Xcode's Run for the Mac app.
- The engine lives in `Sources/TheseusCore/` and is compiled into both apps: keep it free of AppKit and UIKit, and build both (`make build` and `make ios`) after changing it. Phone-specific tuning goes in `EngineProfile.shortChat`, not in `#if os(iOS)` branches.
- **Testing is tiered; see DEVELOPER.md, "Testing".** To test a version, use the `test-theseus` skill (`.claude/skills/test-theseus/`): it runs `make test-replay`, `make test-live` and `make test-live-long` and writes one `REPORT.md` with pass/fail checks.
- **Test from the command line, not the GUI.** `make replay FILE=… OUT=runs/<name>` runs the real engine headless; read `runs/<name>/summary.md`. `make score RUN=… REF=samples/reference/<clip>.md` scores the map. For a call-free smoke test: `ARGS="--lines 1-3 --proactivity off --no-map"`.
- Replays and scoring call the Claude API and cost money: a 35-minute clip costs around $1. Ask before running long clips or repeated benchmarks.
- Scripted launches of the Mac app always pass `--record-frames <dir>`: it keeps the app in the background and writes a crash to `<dir>/crash.txt` instead of showing the person at the Mac a crash dialog. Stop it with `kill <pid>`, never `kill -9` first.
- To check UI, `make open RUN=runs/<dir>` shows a run in the app as it ended.
- Behaviour lives in prompts and tunables: `PromptText.swift` and `Prompts.swift` for prompts and schemas, the top of `Session.swift` and `Models.swift` for timing and limits. Change those before adding code paths.
- iPhone: `make test-ios` replays a transcript through the app in the Simulator and saves screenshots; look at them. `make test-live-phone` runs the live Mac tier with the phone's settings. Live listening on the phone itself needs a real iPhone (the Simulator has no speech recognition). The `test-theseus` skill covers both apps.

## Fix the tools as you go

If a script, dev tool, agent instruction or skill gets in your way or turns out to be wrong while you work on something else, fix it without asking first, yourself or through another agent. Keep the fix small and apart from your task: its own branch and its own pull request, which you may push and open for this without being asked. Tell the owner what you fixed; the owner merges it. This doesn't cover changes to the Mac or iPhone apps.

## Rules

- **Claude only.** Research uses `claude-opus-5-5` on both apps (Sonnet lost the phone's A/B test on wrong cards); map, triage, merge and tidy use `claude-haiku-5-5`. Suggest Edits in podcast mode uses the research model. Don't add other providers.
- **Cost target:** $2 per hour of talk on Balanced, which costs about $1.50 with the map on. Going over it is allowed when the trade is measured on both sides and justified. It doesn't cover Eager, which costs about $2 to $3 an hour. Check `summary.md` cost after changes that add calls or searches.
- **Card accuracy is the top quality goal, not a hard requirement.** The working target: in a long discussion of 30 to 40 cards, one or two wrong ones is acceptable. Accuracy, latency and cost trade against each other, so measure both sides of a trade and justify it. A card with no source from that turn's search must stay low confidence. Only an answer to a question may skip the search, when it is settled general knowledge, and its card says so. Prefer no card to a doubtful one.
- **Saved sessions must stay readable.** A new field on anything saved with a session (`Models.swift`, `ReasoningNote`, `SessionSummary`) must be optional, not just have a default. Never edit the version 1 file in `testASessionSavedByVersion1StillOpens` to make it pass.
- **Languages are data.** A session is held in one language, an entry in `SessionLanguage.tested` (`Language.swift`; DEVELOPER.md, "Languages"). Never branch on a language in code. For text people said or Claude wrote, count words with `wordCount`, measure lengths with `columns` and join with `Words.join`, not `split(separator: " ")`, `.count` or `+ " " +`. Prompts stay in English, and what an English session sends must not change (`Prompts.inLanguage`). A fixed word shown inside a session (on a card, the map, the topic list or the recap) is a `SessionText` case with its wording in each language, never a string in the view; saved values stay in English and are translated only when drawn. The list is short on purpose: every language on it has to be checkable, so don't add one without the checks in DEVELOPER.md.
- **Credentials:** the CLI reads `ANTHROPIC_API_KEY` from `./.env` or the environment and must never touch the Keychain (it triggers macOS prompts). Never commit `.env`, keys, `runs/` or `samples/external/`.
- **The owner's own recordings and sessions are private.** Nothing from them goes into the repo, tests, demos or pull request text. Use the made-up samples or public talks.
- **No links to project pages.** Files in the repo never link to or mention the owner's private Claude project or its pages. Write the fact itself in the repo instead. Those pages may link to the repo.
- **README:** write short, plain, full sentences that say what a feature does, not "Label: fragment" bullets. Detail goes in [docs/user-guide.md](docs/user-guide.md).
- **Git:** `main` holds the released Theseus app; each version goes to `main` through a PR from its own branch. Commit only the files you changed (check `git status`; leave stray files like `.DS_Store`). Don't push unless asked, except for tool fixes (above).
- **UI:** before changing any view (`Sources/Theseus`, `Sources/SharedUI`, `iOS/App`), read and follow the `apple-ui` skill (`.claude/skills/apple-ui/SKILL.md`): Apple's guidelines as this project applies them. Keep it native and quiet: system controls, SF Symbols, no custom chrome. Developer-only UI goes in the Developer menu, which is off unless turned on in Settings.
