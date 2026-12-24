# Theseus v1.0

> Sing to me, Muse, of the talk that goes wandering, turn after turning,\
> deep in the maze where a claim, half remembered, comes bellowing at us,\
> bull-headed, sure of itself, and with nobody there who can check it.\
> Many went in with a question, and few could say afterwards whither.\
> Theseus sits at the table, and quietly pays out the thread there:\
> topic by topic it winds, every fork of the argument charted.\
> When the beast roars out a number, it asks where the number was born, and\
> comes back with sources in hand; if it cannot be certain, it says so.\
> Call it by name and it answers; stay silent, and still it will listen.\
> So, when the evening is over, and someone asks, "How did we get here?"\
> follow the thread to the door. You will find every turning is on it.

---

**An AI co-host that listens to your discussion, checks the facts, and maps the argument as you talk.**

Good conversations lose the thread. Someone cites a number nobody can check, and an hour later no one remembers how you got here. Theseus listens along on your Mac or iPhone. It brings up short cards with sources when a claim is worth checking, and keeps track of the topics you've covered. On the Mac, it also draws a live map of the argument. If you want something answered, just say "Hey Theseus". And if you're recording a podcast, the Mac app can record and export the episode too.

## New since the v0.6 alpha

- **Podcast mode (Mac):** record a session, trim it, even out the loudness, cut the false starts Theseus finds, and export an episode. Turn it on in Settings.
- **Card levels:** Balanced (the default) checks up to 3 claims in any 10 minutes and lists the rest. Quiet only lists them, for you to press **Check**. Off waits to be asked. Eager (Mac only) checks nearly every claim and points out reasoning that doesn't follow.
- **A better map:** on the Mac, a new topic shows within about 15 seconds and a point about half a minute after it's argued. On both apps, open a point to see its card.
- **Quicker answers:** general knowledge questions are answered at once, and the card says there was no web search. Anything else is searched first.
- **A clearer status line:** what the microphone is doing, and when a card may be on its way.

## Good to know

- **Open the sources for anything that matters.** A verdict is the model's judgement, and speech recognition can mishear names and numbers.
- **Cards take about 10 to 40 seconds** to arrive after a claim.
- **Keep the iPhone unlocked during a chat.** Cards and the map wait while it's locked.
- **On the Mac, press End when you finish,** so the map gets its final tidy.
- **English only.** The [design notes](https://github.com/supreme-gg-gg/Theseus/blob/main/docs/design.md#known-limitations) list every known limitation.

Theseus uses your own Claude API key. On Balanced, expect about $1.50 per hour of talk on the Mac, and $0.30 to $0.80 for a 20-minute chat on the iPhone. The [user guide](https://github.com/supreme-gg-gg/Theseus/blob/main/docs/user-guide.md) covers both apps in detail.
