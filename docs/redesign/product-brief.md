# Theseus v1: Product Brief (draft for review)

_Status: brainstorm output, tentative. Nothing here is final. Feedback welcome on every section._

## What it is

Theseus becomes **one Mac app that runs a whole podcast session, from recording to a Spotify-ready file**, with an AI research assistant working quietly in the background while we talk.

It replaces three things we do by hand today:

| Today | In Theseus |
|---|---|
| OBS: pick the audio device, hit record | Open the app, start the episode, record |
| Searching things up mid-conversation | Theseus shows facts, numbers, news and definitions on screen |
| Audacity: pulling down loud moments with the envelope tool | Done automatically after recording, then export |

**Who it's for:** us first. It's built for podcast hosts generally, 2–4 people recording in person around one laptop. Other hosts could install it from GitHub releases later. We don't publish on the App Store and don't add complexity for that case yet.

## How a session works

1. **Before:** open or create an episode. Optionally load our episode outline (exported from Google Docs as Markdown) so Theseus knows what we plan to cover.
2. **During:** hit record. Everyone talks. One person handles the app.
   - Theseus listens and puts research cards on the shared laptop screen.
   - We can ask it directly by saying **"Hey Theseus, …"** or pressing a **hotkey**.
   - A small status indicator always shows Theseus is listening and working, so a stalled assistant is obvious right away, not at the end.
3. **Pause / resume / stop:** at any time, as often as needed, including closing the app and coming back later. It must be reliable. Each stretch of recording is a "take", and the episode keeps them all.
4. **After:** the app evens out the loud moments automatically, normalizes the volume for Spotify, and exports the file. Anything unusual can still go to Audacity by hand.
5. **Catalog:** a simple list of past episodes and their recordings.

## How Theseus behaves during an episode

- **Backstage only. It never speaks.** The audience never hears it. Speaking caused the biggest problems last season, and we decided the value is in the research, not the voice.
- **What it shows:**
  - **Numbers and data:** "what's the actual figure?"
  - **News and current events:** "did that really happen, and when?"
  - **Facts and checks:** when something said sounds wrong or one of us is unsure ("don't quote me on this")
  - **Terms:** short definitions of things one of us didn't know
- **Sources:** every card links to where the information came from, so we don't have to verify it ourselves.
- **Uncertainty:** low-confidence cards are visibly marked, never presented as fact.
- **Direct questions vs. proactive cards:** answers to "Hey Theseus" look different from cards Theseus offers on its own, so it's always clear which is which.
- **Restraint:** it should help without flooding the screen. How proactive it is by default is a **design question for the next round** (see below).
- **Memory:** it remembers the whole episode, across pauses and takes, so it doesn't repeat itself and can connect to earlier parts of the conversation.

## Principles

1. **The recording is never at risk.** If the AI fails, recording carries on. The raw audio is always kept untouched, and edits happen on a copy. For the first few episodes we also keep OBS running as a backup.
2. **Automate what every podcast repeats.** Device setup, recording, loudness and export shouldn't take any manual effort. We are **not** rebuilding Audacity: there's no timeline editor.
3. **Glanceable, not readable.** Hosts are talking, not reading. Anything on screen should make sense in about 2 seconds.
4. **Tested before we record.** Theseus gets tested by replaying our Season 1 episodes, so we know it reacts correctly before a real session, where stopping to fix something is very costly.
5. **Start small.** v1 is a podcast-only, English-only Mac app for us.

## Not in v1

- Theseus speaking on air
- Show notes / post-episode reports
- Timeline editing, or stitching and rearranging takes
- Separate mics per person and speaker labels
- Remote guests, video, live streaming

## Later ideas (v2+)

- **Phones as extra screens:** scan a QR code and see Theseus's cards on your own phone.
- **Phone as the recorder:** for when no Mac is available. Possible, but not the main use case.
- **On-air Theseus:** revisit if we ever want the audience to hear it.

## Open questions for review

1. **Cards (next design round):** how many on screen at once, how long they stay, whether the operator can pin or dismiss them, and how often Theseus should offer things unprompted.
2. **"Hey Theseus" false triggers:** we say "Theseus" in normal conversation (it's the show's cohost). Is the hotkey enough as the reliable path, with the phrase as a convenience?
3. **Takes on export:** when an episode has several takes, should export join them in order into one file automatically?
4. **Crash recovery:** what should happen if the app crashes mid-take? To be decided later. The minimum is never losing audio already recorded.
5. **Anything missing?** Is there a part of our workflow, before, during or after recording, that this doesn't cover?
