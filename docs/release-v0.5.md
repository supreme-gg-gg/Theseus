# Theseus v0.5

The first release with both apps: the Mac app for long debates and podcasts, and an iPhone app for short chats. They share one engine. Theseus isn't on the App Store; you build it from this repository ([README](../README.md)).

**You need:** macOS 27 or iOS 27, Xcode 27, and a Claude API key.

## What it does

| | Mac | iPhone |
|---|---|---|
| Listening | Built-in or any mic, or one mic per person on an audio interface. Speaker labels on device. | The phone's own mic, with speaker labels on device. |
| Evidence cards | Checks claims as you talk. Ask with "Hey Theseus", ⌃⌥Space or the Ask box (⌘K). | Same engine. Hold **Ask** to ask out loud, or tap to type. Cards stay until the chat ends. |
| Argument map | Live on screen beside the cards. | **Now** shows the current topic's latest points (**All points** for the rest), with earlier topics below the cards. The full map is in each chat's detail. |
| Controls | **Listen**, **Pause** and **End** (⇧⌘E). | **Pause**, **Resume** and **End**. |
| After the talk | A one-screen recap (⌘R), with Copy as Markdown. | A recap tab, plus Map, Cards and Transcript tabs. |

How it works is in [Architecture](architecture.md). Why it behaves this way, and the Mac and iPhone settings side by side, are in the [design notes](design.md).

## Changes in the release pass

These came from the v0.5 code audit and the first live tests.

- **Card accuracy:**
  - A card cites only sources that turn's search returned, and "disputed" needs high confidence.
  - A card written by a fallback model isn't shown.
  - Cards are labelled the same way on both apps.
- **Audio:**
  - The mic restarts by itself when the input changes (AirPods, a headset or another default mic).
  - Speaker labels survive a pause or restart within a session.
- **Cost:** the transcript is cached in fixed blocks, and each call is priced as it comes in. A reply that was cut off is counted and retried.
- **Map:** every chat gets a final tidy when it ends, including short Mac sessions.
- **Mac End button:** End stops listening, finishes the map and shows the recap, as on the phone.
- **Phone:** Pause and Resume; the current topic's points in Now; earlier topics in a short list.
- **One look on both apps:**
  - Cards have the same header ("Fact check · Supported") and colours, the same "Re:" line, the same tint for answers, and the same Hide.
  - Both apps show a Checking placeholder while a claim is being looked up.
  - Claim status has the same colours everywhere: agreed green, contested orange, unresolved blue, not explored yellow.
  - Each speaker keeps one colour, even after being renamed.
  - The recap has the same sections on both apps, including what is left to pick up and the estimated cost.
  - Transcripts show the time since the start.
  - The card level is called "Balanced" on both apps.
  - The Mac can test and remove its API key.
  - Deleting a chat on the phone always asks first.
- **Safety of your data:** a file that can't be read is set aside as `*.bad` instead of being overwritten. A failed save is shown in the status line. The Mac carries on the newest session after a relaunch within 30 minutes.
- **Tests:** `make test` runs 32 unit tests with no API calls.

## Known limitations

The full list is in the [design notes](design.md#known-limitations). The ones you are most likely to meet:

- **Keep the phone unlocked during a chat.** While it is locked, transcription carries on, but cards and the map wait until it is unlocked.
- **Speaker labels are approximate**, and speech recognition can mishear names and numbers. Theseus shows a possibly misheard figure as plain data rather than calling it wrong.
- **Cards take roughly 10 to 40 s** to arrive after a claim.
- **English only.**
- **Quitting the Mac app** without pressing End skips the final map tidy.

## Testing status

| Checked | How |
|---|---|
| Both apps build, and the unit tests pass | `make build`, `make ios`, `make test` |
| The engine end to end: cards, map, cost | `make test-replay` on two transcripts. 8 of 8 checks passed. |
| iPhone screens: Now, All points, Earlier topics, Pause and Resume | The Simulator, with a saved session (`-showLive`) |
| Mac End button in the toolbar (disabled on a session that heard nothing new), and the shared card, map and title look | The app, with a saved run opened |
| Phone Home, recap, map, cards and transcript with the shared look | The Simulator, with a saved session |
| Mac `--playback` of a saved run (cards and map arriving over time), recorded as the README GIF | The app, no API calls |
| Mic restart on an input change, Pause with a real mic, Resume after a call | **Not yet.** This needs a real iPhone: the on-phone checklist in [DEVELOPER.md](../DEVELOPER.md#testing) |
