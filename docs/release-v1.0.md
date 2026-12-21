# Theseus v1.0

Theseus listens to a live discussion and works in the background. It checks claims as **evidence cards** with sources, and keeps a live **argument map** of the topics and each side's points. There is a Mac app for long debates and podcasts and an iPhone app for short chats.

## What it does

| | Mac | iPhone |
|---|---|---|
| Listening | Any microphone, or one per person on an audio interface, with speaker labels worked out on the Mac. | The phone's own microphone, with speaker labels worked out on the phone. |
| Evidence cards | Checks claims as you talk, as often as you choose. | The same. Cards stay on screen until the chat ends. |
| Asking | Hold ⌃⌥Space while you speak, say "Hey Theseus", or type (⌘K). | Hold **Ask** while you speak, say "Hey Theseus", or type. |
| Argument map | Live on screen beside the cards. | The current topic while you talk; the full map in each saved chat. |
| Reasoning notes | On the Eager level, points out a step in an argument that doesn't follow. | Shown in sessions shared from the Mac. |
| Afterwards | A one-screen recap, which you can copy as Markdown. | Recap, map, cards and transcript for each chat. |
| Podcast mode | Off by default. Records the audio of a session on the Mac, then exports it as one episode, trimmed and with even loudness. | Not on the iPhone. |
| Sharing | Send a whole session to another Mac or an iPhone with AirDrop, and continue it there. | The same, to a Mac or another iPhone. |

## New since the v0.6 alpha

- **Podcast mode (Mac):** turn it on in Settings to record a session while Theseus listens, then use **Export Episode…** to listen back, trim the ends, even out the loudness and save an M4A file to upload. It is hidden until you turn it on.
- **Map:**
  - It takes every card into account, so a question that a card has answered no longer shows as unanswered.
  - A point with a card has a small symbol, and opening the point shows the card.
  - Every topic keeps an up-to-date summary, and garbled text is cut off or refused.
- **Status line:** the same on both apps. It always shows what the microphone is doing, and adds "Researching" or "Answering" only while a card may be on its way. If there is sound but no words are recognised for 20 seconds, it says so.
- **"Hey Theseus":** more mishearings of the name are understood.

## Known limitations

- **Keep the iPhone unlocked during a chat.** While it is locked, the transcript carries on, but cards and the map wait.
- **Speaker labels are approximate**, and speech recognition can mishear names and numbers.
- **Cards take roughly 10 to 40 seconds** to arrive after a claim.
- **English only.**
- **On the Mac, press End when you finish.** Quitting without it skips the final tidy of the map.

The full list is in the [design notes](https://github.com/supreme-gg-gg/Theseus/blob/main/docs/design.md#known-limitations).

## Cost

Theseus uses your own Claude API key. Expect about $0.60 to $2 per hour of talk on the Mac, and $0.40 to $0.80 for a 20-minute chat on the iPhone.
