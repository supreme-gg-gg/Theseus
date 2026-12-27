# Theseus design notes

How the apps behave and why. The Mac and iPhone apps share one engine; where the phone differs, it says so under "On the iPhone". For building and testing see [DEVELOPER.md](../DEVELOPER.md).

## Argument map

A standard argument-mapping structure, adapted for live speech:

- **Central question** (root): from your outline if you give one, otherwise inferred and refined. It must cover the whole discussion, in at most 15 words.
- **Topics** (threads) under the root, then **claims** with **For** (green) and **Against** (red) children. Rebuttals can nest under a for or against point.
- **Open questions** (teal) and **gaps** (yellow, dashed): important points nobody has raised yet, such as a missing counterargument.
- **Status** on claims: agreed, contested or unresolved.
- **Evidence badges:** `?` checkable but unchecked, `✓` supported, `✗` disputed, `±` mixed. A point gets a verdict badge only from a card that checked that very claim: a fact mentioned beside an opinion says nothing about the opinion, and a question never gets one. A later card on something else leaves the badge alone, and a point folded into another doesn't pass its verdict on. `?` claims are offered to research as candidates.
- **Drift:** each topic is on track, a tangent (dashed orange) or off track (faded, tagged). Off-topic talk is kept, not dropped.
- **Now:** the node being discussed is outlined and kept in view.

### Short-term and long-term memory

- **Live step, on the Mac in two calls (Haiku):**
  - **Where the talk is, about every 20 s.** A quick call *routes* the new lines (continue the active topic, switch back to an earlier one, start a new one, or a tangent; a distinct subject held for a while counts as new) and says which point is being discussed. It adds no points, so a new topic and the "now" marker show within about 15 s. It sees the last ~400 words, the active topic's subtree, and every other topic as one line with a rolling summary. A new argument on the same subject is not a new topic. Lines said before there is a first topic go to it.
  - **What was argued, once the words not read yet are 15 s old** (at the next quick call for a topic with no points yet, and when the talk leaves a topic). A second call reads everything said on the topic since its last read, with ~400 earlier words as context, and edits **only that topic**. It is told how much talk that is and aims for one new node per minute of talk; the code allows one new node per 100 words read, at most 3. A point that repeats one already there becomes an update and doesn't count.
  - **Why two calls.** One call that does both adds a point nearly every time it runs. On the Shapiro debate (December 22, map-only replays) the two calls added 58 to 66 points instead of 79 to 98 and had 13 to 22 folded away again instead of 18 to 35. They covered 81 to 89% of the reference points in five runs against 81 to 86% in three, with 1 to 4 wrong points against 2 to 4. A point was on the map a median 16 to 17 s after it was said, against 19 to 22 s. The map's calls cost about $0.14 an hour.
- **Live step in one call (the iPhone, about every 20 s; the Mac's fallback, about every 40 s):** one call routes the new lines and edits the routed topic, with at most 2 new nodes per step. The phone keeps it because it already runs every 20 s: there the two calls made a thinner map no sooner (17 points against 37 on a 20-minute chat). `EngineProfile.twoCallMap` holds each device's default. To switch: `defaults write app.theseus.mvp map.split -bool NO` (or `YES`), or `replay --map-step one|two`.
- **Both:** at most 6 top-level topics.
- **Topic merger (Haiku):** when the talk leaves a topic, every ~10 minutes on a long one, or sooner once a topic is over ~14 nodes, it tidies that topic using only what was said on it. It folds minor detail and duplicates into a parent (kept in an archive with an alias, shown under "N related points folded in" when you click the node), moves misplaced nodes, puts a reason on the right side of the point it hangs under (for or against that point, not the topic), shortens labels, corrects a point that doesn't match what was said, sets status, adds up to 2 gaps, and can **split** a topic that holds two subjects. Its budget is about 10 visible nodes per topic.
- **Cards on the map:** the live step and the merger both see the cards, plain data and answers included, so a question that a card answered isn't called unanswered. A point with a card shows it when clicked; a verdict has its own badge, and a card without one gets a small document symbol.
- **Garbled text:** a stray bracket at the end of a summary or label is cut off, and code or a placeholder is refused, so the text from before stays.
- **Global tidy:** every ~10 minutes from the start of the session, or sooner with many topics (never in the first 12 lines). It sees only the one-line topic outline and groups or reorders topics. An outline topic nobody turned to, but whose question was argued under another topic, is folded into that one, so it isn't listed as left to discuss. It is the only pass that changes the central question, at most every 10 minutes and only when 2 or more topics fall outside it. A topic that was split, grouped or moved stays put for 10 minutes, and a group named like one of its members is refused, so topics don't get re-nested.
- **Edit log:** every change goes to `map-edits.jsonl` with the node before and after.
- **View:** the active topic is open. Other topics fold to their glance form: status, open gaps and a one-line summary, with `+N` to expand the claims. The camera frames the whole active topic (or the whole map when it fits at a readable size), between 0.85x and 1.15x zoom. It follows topic changes with about 20 s of hold, so a one-line aside doesn't move it, and it never moves within 15 s of you touching the map.
- **Focus mode:** pressing Listen hides the session sidebar and the transcript so the map gets the room; Pause brings them back. Opening the transcript while listening keeps it open.
- **End (⇧⌘E):** stops listening, lets running calls land (a check at most 20 s, a question at most 90 s; one that takes longer leaves a card or goes on the list), brings the map up to date with its final global tidy, and shows the recap. The session stays open as it ended, and Listen continues it like any past session.

## Cards

| Question | Default | Where to change it |
|---|---|---|
| Cards on screen | 4 at once, pinned first then newest. Proactive cards fade after 3 minutes unless pinned, but the 2 newest always stay; answers to direct questions stay until dismissed. The clock icon shows every card. | Settings |
| Looking for claims | Haiku reads what was just said and picks at most one claim worth checking, for a fraction of a cent. **Balanced:** every 15 to 20 s while people talk (at least 15 s and 15 new words apart, and not while a claim is being checked). **Quiet:** 75 s / 50 words. **Eager:** 20 s / 15 words, plus [reasoning notes](#reasoning-notes). **Off:** never. A hedge like "don't quote me" triggers a look within ~10 s. | Menu in the Cards header, and the Session menu; `Proactivity.pacing` in `Models.swift` |
| What gets checked | Opus with web search, about 7 cents a claim and nearly all of the cost, so this is what the levels change. **Balanced:** at most 3 checks per 10 minutes (18 an hour); the third is kept for a claim Haiku marks as disputed, doubtful or central. **Quiet:** none on its own, and no reminders of a project's earlier sessions either. **Eager:** every claim it picks, up to 7 cards per 10 minutes. The check itself is the same on every level. | `Proactivity.checksNow` in `Models.swift` |
| Worth Checking | On Quiet and Balanced, a claim that wasn't checked is listed under the cards with a **Check** button, newest first, 3 at a time. A claim that says what a listed one or a card already does is left out. Each row says "Not checked yet", so it can't be read as a card. Checking one makes a card and takes it off the list, or leaves it as "Checked, no clear answer". At most 2 run at once. "4 to Check" beside the Cards heading scrolls down to the list. | `ClaimList.swift`, `Session.checkListed` |
| Research depth | 2 web searches per proactive card, 3 per direct question. | `Session.swift` |
| Wake phrase | *hey / hi / ok* + *Theseus*; after *hey*, also mishearings like "thesis", "these us", "sis" or "CCS" (alone they are ordinary words). The rest of that line is the question; with fewer than 3 words after it, the next line is, if someone starts saying it within 10 s. Holding Ask is the reliable path: hold **⌃⌥Space** on the Mac, or the Ask button on the iPhone, while you speak, and let go to send. Whatever was being said when it is pressed stays an ordinary line; everything said while it is held is the question; after letting go, Theseus waits 0.6 s for the last words and then goes back to listening as usual. If the mic was off, holding ⌃⌥Space turns it on and letting go turns it off again. A quick tap only shows how to ask, and the keyboard button (⌘K on the Mac) types a question. At most 2 questions are researched at once; more wait their turn. | `wake` regex in `Session.swift` |
| Accuracy | A card shows only sources that this turn's web search returned. An unprompted card needs at least one, medium or high confidence, and high confidence to say "disputed"; when a dispute would hinge on a number or name speech recognition may have misheard, it shows the figure as a plain data card instead. Answers to questions always show, with "Couldn't verify: treat with care" on both apps when confidence is low, or "Answered without a web search" when it was settled general knowledge. | `Session.cards(from:…)`, `PromptText.swift` |

## Status

One line, the same on both apps (`Sources/SharedUI/StatusLine.swift`): under the cards on the Mac, under the time on the iPhone. It has two parts, so one never hides the other:

- **The microphone:** Listening, Paused, Not listening (Mac, nothing heard in this session yet), Starting…, or "Sound, but no words" after 20 s of sound that speech recognition gets nothing from.
- **A card on its way:** Answering (a question) or Researching (a claim). Looking for claims and updating the map happen all the time and often lead to nothing, so they aren't shown; the Mac's tooltip has them.

An error takes the words' place on the Mac, with the microphone's symbol still beside it; the iPhone shows it in a banner.

## Reasoning notes

A third feature next to the map and the evidence cards: a note that a step in someone's argument doesn't follow (a common fallacy, an unstated assumption, a speaker contradicting themselves, numbers that don't add up). A card is a checked fact with sources. A note is a suggestion, so it looks different (purple, "Reasoning · False dilemma", no verdict) and always has a Dismiss button. Disagreement, opinions and values get no note.

- **Only on Eager.** Pointing out a gap in someone's argument is the most forward thing Theseus does, so Off, Quiet and Balanced never do it; the map step isn't even asked for flags. The iPhone has no Eager level, so it makes no notes, but it shows the ones in a session shared from the Mac.
- **On demand, not on a timer.** The live map step already reads every new stretch of talk; its output has one extra field, `reasoning_flag`, usually empty. Only when it is filled does the card model (Opus, no web search) review that line and either write the note or drop it.
- **The bar:** would most listeners who haven't picked a side agree the argument takes a leap? It needn't be a named fallacy; the card model decides. Three limits always hold: the speaker means it, the problem is in the reasoning rather than the facts or values, and nobody has already pointed it out. It gives a one-sentence reason for every review, logged in a replay's `events.jsonl` and `summary.md`.
- **Pacing:** notes are at least 60 s apart; a flag raised in between waits up to 4 minutes. At End, up to 2 waiting flags are reviewed for the recap. A cost ceiling silences notes too, and without the map there are none.
- **Rules in code** (`ReasoningRules`): medium or high confidence; the quote must really be in the transcript, word for word apart from case, punctuation and "um"; a contradiction needs two quotes from the same labelled speaker (labels given the same name count as one); a sum needs two numbers, and an easily misheard one (fifteen / fifty) must have been said twice; the same point isn't noted twice, even after it was dismissed.
- **On the map:** the node gets a purple bubble, apart from the round evidence badge. A folded topic shows it for a note on anything inside. Dismissing the note removes it from the column, the map and the recap (All cards can bring it back on the Mac).
- **On screen:** at most 2 notes in the Mac's column, fading like unpinned cards (the badge stays); on the phone they stay in the stack.
- **Off switch:** Mac Settings → Reasoning notes; `replay --reasoning off`.

## On the iPhone

The phone runs the same engine with the short-chat profile (`EngineProfile.shortChat`), tuned for 5–30 minute chats where people glance at the phone now and then:

| | Mac | iPhone |
|---|---|---|
| Layout | Map beside the cards | Portrait: the current topic with its latest 4 points (Show All Points opens its outline), cards, then up to 3 earlier topics (Show All for the rest); the full map is in the chat's detail |
| Map step | Two calls: where the talk is about every 20 s, what was argued once 15 s of talk is unread | One call, about every 20 s |
| Unprompted cards | 2 searches a check | 1 search a check, otherwise paced the same; cards stay until the chat ends |
| Card model | Opus | Opus (Sonnet made a wrong card in the Dec 17 test) |
| Regrouping | Topic merger every ~10 min, global tidy every ~10 min and once at **End** (or when a session is left without End) | First central question after 3 min; at End each topic not tidied yet, then one global tidy; Mac cadence after 20 min |
| Gaps per topic | 2 | 1 |
| Reasoning notes | On Eager | None (no Eager level) |
| Cost ceiling | none | Unprompted cards stop at $2.50 per chat; Ask and Check still work |

The search counts differ on purpose for now (1 per unprompted card and 2 per question on the phone, against 2 and 3 on the Mac): matching them needs a new cost target for the phone and a benchmark rerun first. Everything you see is otherwise the same on both apps: the card header and colours, the "Re:" line, tinted answers, "Hide", the status line, the Researching placeholder, claim-status colours (agreed green, contested orange, unresolved blue, not explored yellow), speaker colours and the recap's sections come from shared code in `Sources/SharedUI` (`Style.swift`, `CardParts.swift`) and `Recap.swift`. Verdict and status colours are on the symbol only, and each has its own shape, so neither colour-blind readers nor low contrast lose the meaning.

Other phone behaviour: **Pause** stops the mic and the engine (no calls, nothing spent; a question already asked is still answered) until **Resume**, and **End** works from either state; a "Researching" placeholder shows while a claim is researched (the card itself only appears once its sources are checked); a haptic and, while another app is in front, a notification announce each card; calls and Siri pause listening and it resumes when iOS allows, when you come back to the app, or on **Resume** (which also retries after a microphone error); a new headset or a change of input restarts the microphone without ending the chat; the first Listen downloads the speech and speaker models with a progress bar.

## Speakers and live lines

On the Mac, Settings → Microphones picks the input and the setup: **one shared microphone** (the default, for a Mac's built-in mic) with optional on-device speaker labels, or **a microphone for each person** on a multi-channel interface. Labels are prefixed to each line in prompts (`L12 [0:04:10] Ben: …`), so the map and cards can say who holds which position. The iPhone always listens with its own mic (even with AirPods connected, since a headset mic hears only its wearer) with on-device speaker labels. Labels stay with their voices across a pause or a microphone restart within a session, and start again from Speaker 1 in a new one; a saved session that is continued numbers new voices on from its last one. In continuous speech a line is cut at the last sentence end once it passes about 30 words, so cards and the map don't wait for a pause. When the audio input changes while listening (a headset plugged in, the default mic switched), the microphone restarts by itself; if it keeps changing, listening stops with an error.

## Past sessions and recap

Every session saves itself as it goes, including a small `summary.json` index entry (title, date, length, card count, central question, topic names, plus the estimated cost and median card latency for tuning) and `usage.json` (tokens and cost per model). The sidebar reads only the summaries, so it stays fast with many sessions; sessions with no lines and no recording aren't listed. Reopening a session restores it as it ended, with every card shown; pressing Listen continues it, and its cards fade as usual from then on. On launch the Mac carries on the newest session if its last line was under 30 minutes ago, and otherwise starts a new one.

The recap is built from the map and cards with no model call: central question, each topic with its summary and its agreed / contested / unresolved / unexplored points, the topics grouped under it with theirs, outline topics never discussed, and every checked claim with its verdict and source. `Recap.swift` is shared by both apps. On the iPhone the recap is the first tab of each chat, next to Map, Cards and Transcript.

### Projects (Mac)

- **One project per session, or none.** The session says which (`SessionMeta.project`), so moving a session changes one field. Projects aren't shared between devices: a session that comes back keeps the project it has here, and one whose project this Mac doesn't have shows as being in none.
- **An index instead of a search engine.** A year of episodes is a few tens of thousands of words of topics and points, which the cheap model can read whole. It costs about a tenth of a cent for five episodes, and there is nothing to keep in step but the maps.
- **Two steps, so an answer is fast and grounded.** Haiku says where to look (about 1 s), Opus answers from those lines (3 to 5 s). Code then looks for every quote in the transcript and drops those that aren't there; an answer with none left says that nothing was found.
- **"Not found" is a claim too.** It says how many sessions were looked through, that a passing remark could be missed, and which sessions have a part nobody could read.
- **Themes come from connections, not from a summary.** After a session, Haiku finds where it returns to something said before, and Opus finds the two moments, with the words of both. Code drops a connection whose words aren't in the transcripts. A theme is a group of connected topics, so everything on its page leads to a moment.
- **Where a theme stands is written fresh each time,** from the quoted words and never from the last version, so a mistake can't be carried on. It says only what those words say: no motives, no strength of feeling.
- **Quotes are shown as whole sentences.** A few clipped words can be unclear, or sound like more than was meant. So the screen shows the sentence they are from, with the one next to it when it is short, always the same speaker's and about 240 characters at most. What was said a minute later can still matter, which is why every quote has a button to its moment.
- **Only the shared subject is shown, not how two points relate.** Opus also says whether two moments make the same point, take opposite sides, pick up an open question or show a change of mind. Those relations are saved, and no screen shows them: 5 of 7 were right in the second blind test. In the third, with better instructions, 5 of 6 were, and all of them were of one kind. That is too few to go by. Their words are among a theme's quotes, except those of a change of mind. `RecapConnections.shown` lists the kinds people see.
- **The recap names a shared subject and shows no quotes.** In the third test (ten excerpts of a public podcast, blind judge), 11 of 12 shared subjects were right, but 3 of those 11 had a quote that was unclear or misleading without the lines around it. The buttons open both moments in full.
- **The reason for a connection isn't shown either.** In the first test, the two connections out of 11 judged wrong had right quotes and a wrong sentence about why.
- **What is left out stays on disk.** Leaving a session or topic out hides its connections, so bringing it back costs nothing.
- **Reminders are held back.** Someone has to refer to a particular thing said before, the lines have to match clearly, and more than half of the moments have to be new. Nobody asked, so a wrong guess is worse than nothing.
- **A button's name comes from the title** ("Episode 9…" gives "Ep 9"), otherwise the date, so adding an old recording renumbers nothing.
- **While listening, a button previews.** Opening another session ends the current one, so that takes a second click.

### Podcast mode (Mac)

A switch in Settings, off by default; until it is on, nothing about recording shows. The app isn't a podcast tool: this records a session, makes it ready to upload, and leaves real editing to other apps (**Show Original in Finder**).

- **Recording comes first.** The recorder shares nothing with speech recognition, so it goes on if transcription or Claude fails. It writes as it goes, so a crash or force quit keeps what was said. If the microphone changes, it carries on in a new take; if audio stops being saved, the status line says so in red and it keeps trying.
- **The original is never changed.** The export works on a copy: the takes joined, the ends trimmed, loud moments turned down and the whole set to −16 LUFS. Someone who sits far from the microphone is not turned up on their own.
- **The app's ask sounds are silent while recording**, so they don't end up in the episode.
- **The waveform shows what you will hear.** Its bars are drawn with the loudness change applied when that is on, on one fixed scale (48 dB), so switching it shows what it does. Drawn against the loudest moment instead, both settings looked the same.

**Suggest Edits** finds false starts and offers to cut them. It is the one piece of editing the app does, because it needs the transcript the app can already make.

- **Only obvious restarts.** A speaker breaks off and at once starts the same thing again, or stumbles into a point and takes it again from the top. Cutting something good is much worse than leaving a mistake in, so filler, pauses, emphasis, corrections of a fact or a word, tangents and someone cutting in are never suggested, and when the model is unsure it is told to suggest nothing.
- **The model proposes, the code checks.** The recording is transcribed on the Mac with a time for each word. Opus (the card model) reads the transcript and quotes the words to remove and the words that follow. A proposal is dropped unless the quoted words are in the transcript at that place, the restart comes straight after them, and the talk after the cut says again two words in a row of what is cut (four for a cut of more than 12 words). Cuts are at least 2 words and at most 60 words or 30 seconds. A long transcript goes in overlapping parts, a few at a time.
- **Edges come from the sound, not the transcript.** The recognizer's word times are only good to about 0.2 s and put a pause inside either neighbouring word. Each edge is moved to the quiet just before the next word is heard, so a cut runs from the start of one word to the start of another and keeps the pause the speaker made. Where words run together the edge stays within about 30 ms of the recognizer's time on the side of the word that is kept: leaving a trace of a cut word is better than clipping a kept one.
- **Nothing is cut until Cut is pressed**, one suggestion at a time, after hearing the join. There is no "accept all" and no timeline editor.
- **Every join gets the 10 ms fade** the trimmed ends have, and the loudness is worked out on what is left.
- **A play button answers at once.** It shows Pause or Stop from the press on, and a second press takes it back. The loudness of the episode is worked out once after each change, off the main thread (0.03 s for 25 minutes), and a press that comes sooner waits for it. A join heard before it is cut keeps what the episode's loudness settled on and works out only the seconds it plays: within 0.05 dB of the sound after cutting, and ready in a millisecond. Working the whole episode out again on every press made the button seem dead on a long recording. When a join has played, the playhead goes back to where Play will start.
- **Reviewing is seeing and hearing before and after.** The first version had one unlabelled play button per suggestion, which played the join with the words already gone. Nobody could hear what would be lost, "Then:" read like a replacement, and nothing said what the main player played. So the sheet is now a review tool, laid out as player and waveform on top, the list of suggestions on the left and the chosen one's before and after on the right:
  - *One vocabulary.* A suggestion is **Suggested** until Cut is pressed and **Cut from the episode** after, in the list, the count, the waveform's key and the panel. "Cut" never means a suggestion.
  - *A diff in words.* A row is one line of talk: the words before, the words that would go struck through, the words after. A note says the words are machine-heard and can be wrong.
  - *A diff in sound.* **Original** plays the stretch as recorded and **With Cut** plays the same seconds without it. The seconds either side can be 3, 6 or 10. The screen says which is playing, and the playhead runs through the shaded stretch or jumps it.
  - *The waveform zooms.* Choosing a suggestion zooms to it. Zoom buttons, pinch and scroll work around the playhead, a ruler gives the time, and close in the transcribed words lie under the waveform at their times, the ones to go struck through. Click to put the playhead down, arrow keys to nudge it, Space to play from it.
  - *The main player says what it plays*: the episode as it will be saved. Sections that are cut are hatched and the playhead jumps them.
  - *Edges can be moved, nothing else.* Either edge of the chosen suggestion can be dragged, or stepped a word at a time, and settles in the quiet before a word; **Reset to Suggested** puts it back. That turns "nearly right" into a cut worth making without another app. What was suggested is kept beside what it was moved to, so nothing is lost. There is still no adding a cut of your own, no tracks and no effects. A cut is a stretch with a source, so cuts of your own could later sit in the same list without changing the file.
- **Two more rules for the finder**, from the first real 70-minute review (25 suggestions, 21 right). A run of small words such as "and the" proves a restart only where both the cut and the talk after it begin with it. And a phrase that was already said in full just before the cut is being said twice, not started again. Neither rule catches a short remark from the other speaker that sits inside a restart: the words do come again, so only the person reviewing can tell.
- **Suggestions are saved with the recording** (`audio/suggested-edits.json`, with which ones are cut and any edges that were moved), so reopening the sheet costs nothing. They are thrown away if the takes change.

**Chapters** are the map's topics as a list of times and titles for the episode's description, which Apple Podcasts and Spotify read. They cost nothing: the log says which topic each line was on, and the lines are found in the recording by their words. A chapter follows the talk, not the final map: it is named after the topic as it was discussed, because the top level alone, once the map is tidied, gives chapters of half an hour. Short stretches join the one before, so the next chapter still starts where its topic does, and the person checks the titles.

### Moving a session between devices

**Share** sends a whole session as one `.theseus` file (AirDrop, or any other way to send a file); opening it on the other device adds it to the library with its full transcript, cards, reasoning notes and map, and Listen (Mac) or Continue this chat (iPhone) goes on from there. There is no sync: each hand-over is one file. A Mac session with something new in it is ended first, so the file holds its finished map. Sent back, a session updates the copy it came from. If both copies were continued separately, both are kept.

After a break, speaker detection can't know the voices it heard before, so new voices are numbered on from the last one used ("Speaker 3") rather than risk putting words under someone else's name. Breaks of over 5 minutes don't count towards a session's length, and the phone's cost ceiling counts only what was spent since the session was opened there.

## Known limitations

1. **Speaker labels are approximate.** On one shared mic, voices are told apart on device (FluidAudio's streaming Sortformer, up to 4 voices), labelled Speaker 1, 2, … and renamed by clicking a name in the transcript. A line that spans a quick turn change gets the voice that spoke most. With a mic per person (Settings → Microphones) each input channel is its own speaker, and a line is dropped when another mic was clearly louder (bleed).
2. **Speech recognition** mishears names, jargon and crosstalk.
3. **Evidence quality.** URLs are checked against the search results, but not whether the page supports the card. "Supported" or "disputed" is the model's judgement, and contested science often comes back "mixed".
4. **Latency.** A proactive card lands roughly 10 to 40 s after the claim.
5. **Central question drift** on long talks is limited by the rules above but not yet tested on a 60-minute talk.
6. **English, and six experimental languages:** Chinese (Mandarin), French, German, Japanese, Korean and Spanish. One language per session, no mixing. Outside English, "Hey Theseus", the notes on numbers that don't add up and podcast mode's Suggest Edits and Chapters don't work yet, and lines arrive 12 to 20 seconds at a time. The Mac app has one window; the iPhone app is portrait only.
7. **iPhone needs iOS 27** (the speech framework it uses), and live listening can only be tested on a real phone: the Simulator has no speech recognition.
8. **Cards and the map stop while the iPhone is locked.** The API key is stored so it can be read only while the phone is unlocked, so model calls fail until it is unlocked again; transcription carries on.
9. **Suggest Edits misses some false starts, and its edges are approximate in fast talk.** It finds the long retakes reliably and most short false starts, but two runs on one recording can differ by a few small ones, and the rule that the restart must repeat two words drops some real ones. Where words run together, an edge can be a syllable out, or a short word next to the join ("and", "well") can end up on the other side of the cut from where the list shows it. A suggestion can also take in a remark from the other speaker. **Original**, **With Cut** and the movable edges are there to check and to fix.
10. **A project is searched by its topics and main points.** What the map left out as a passing remark can't be found, and a point filed under an unlikely topic can be missed.
