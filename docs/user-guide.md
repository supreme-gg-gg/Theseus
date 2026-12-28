# Theseus user guide

Everything the Mac and iPhone apps do, and how to use it. For a quick look, start with the [README](../README.md).

- [Set up the Mac app](#set-up-the-mac-app)
- [Set up the iPhone app](#set-up-the-iphone-app)
- [Card levels](#card-levels)
- [Language](#language)
- [Using the Mac app](#using-the-mac-app)
- [Projects](#projects)
- [Import a recording](#import-a-recording)
- [Podcast mode](#podcast-mode)
- [Using the iPhone app](#using-the-iphone-app)
- [Privacy](#privacy)
- [Cost](#cost)
- [Known limits](#known-limits)

## Set up the Mac app

You need macOS 27 on Apple silicon and a Claude API key.

1. **Install it.** Download `Theseus-<version>-mac.dmg` from the [Releases page](https://github.com/supreme-gg-gg/Theseus/releases/latest), open it and drag Theseus to Applications. If macOS says it can't check the app, see the release notes for the one-time step. To build it from source instead, install Xcode 27 or its Command Line Tools (`xcode-select --install`) and run `make run`.
2. **Add your API key.** Open **Theseus → Settings… (⌘,)**, paste the key and click **Save and Test**. An `ant auth login` sign-in or `ANTHROPIC_API_KEY` in the environment also work.
3. **Press Listen.** macOS asks for Microphone access the first time. Speech-to-text runs on your Mac, and the first run downloads Apple's speech model for the session's [language](#language).
4. **Optionally paste an outline** with the **Outline** button. It sets the central question and makes the off-track judgement sharper. Each line at the left edge becomes a topic to discuss, up to 8; from a line over 80 characters only its question is used, and a long note without one is left to Claude to read.

To see which version you have, open **Theseus → About Theseus**.

To try it without talking, turn on **Show developer tools** in Settings, then open **Developer → Replay Transcript File…** and pick `samples/sample-discussion.txt` from this repository.

## Set up the iPhone app

You need an iPhone on iOS 27 and a Claude API key. The app isn't on the App Store.

1. **Install it** in one of two ways:
   - **Sideload** `Theseus-<version>-iphone-unsigned.ipa` from the [Releases page](https://github.com/supreme-gg-gg/Theseus/releases/latest) with a tool such as AltStore, SideStore or Sideloadly, using your own Apple ID.
   - **Build it** on a Mac with Xcode 27. Open `iOS/Theseus.xcodeproj`, pick your team under **Signing & Capabilities**, choose your iPhone and press Run. Later installs need only `make ios-device` with the phone on a cable. The first time, turn on **Developer Mode** on the phone (Settings → Privacy & Security).
2. **Add your API key.** Open **Settings** in the app, paste your key and tap **Save and Test**. It stays in the phone's Keychain.
3. **Tap Listen.** The first time, the app downloads Apple's speech model and the speaker-label model (a progress bar shows), and iOS asks for the microphone.

To see which version you have, scroll to the bottom of **Settings**.

Keep the phone unlocked during a chat. With the screen locked it keeps transcribing, but cards and the map wait until you unlock it. If you switch to another app, cards arrive as notifications.

## Card levels

The level sets how much Theseus checks on its own. The map runs on every level, and you can ask a question on any of them.

| Level | What Theseus does on its own |
|---|---|
| **Off** | Nothing. It only answers what you ask. |
| **Quiet** | Lists the claims worth checking. You press **Check** on the ones you want. |
| **Balanced** (default) | Checks up to 3 claims in any 10 minutes and lists the rest. |
| **Eager** (Mac only) | Checks nearly every claim and adds reasoning notes. |

On the Mac, change it at any time in the menu beside **Cards**. On the iPhone, it's in Settings.

## Language

A session is held in one language: English, or one of six that are experimental: Chinese (Mandarin), French, German, Japanese, Korean and Spanish. Experimental means it works on test discussions and has not yet been tried in enough real conversations, so the language list marks it "experimental". Theseus transcribes in that language and writes its cards, map, notes and recap in it. Their labels are in that language too (a card's kind and verdict, where a point stands on the map, the headings of the recap), so a Chinese or a French session reads in that language throughout. The app around it stays in English: menus, toolbars, Settings, the status line and the hints on how to use it.

- **Choose it before you start.** On the Mac, it is in the menu bar, under **Session → Language**. On the iPhone, it is under **Listen**. What you choose there is for that one session: the next one starts in your usual language again, which you set in Settings. Once someone has spoken, the session keeps its language, also when you continue it later. A [recording you import](#import-a-recording) has its language in the import sheet.
- **One language at a time.** Theseus doesn't follow a conversation that switches between languages. English terms and names inside sentences of another language are fine: the recognizer often misspells them, and Theseus works out the term from what is being said when that is clear, and leaves it alone when it isn't.
- **Each language is heard as its main region speaks it:** Mandarin as in mainland China, French as in France, German as in Germany and Spanish as in Spain. Other accents may be transcribed less well.
- **The first session in a language downloads Apple's speech model for it** (about 350 MB). The system keeps the models of five languages at a time for Theseus. When you use a sixth, Theseus gives one back (never English's while another can go). If you return to that language it starts as usual when the system still has the files, and downloads again when it doesn't: the Mac says "Starting…" meanwhile, and the iPhone shows a progress bar.
- **A language your Mac or iPhone can't transcribe isn't listed.** The list comes from Apple's recognizer on that device.
- **"Hey Theseus" is English only.** In the other languages, ask by holding the key or button, or by typing.
- **Chinese cards are written in Simplified characters**, and their sources may be in Chinese or English.
- **Outside English, lines arrive in longer stretches.** Apple's recognizer hands the other six languages over 12 to 20 seconds at a time (Chinese with little punctuation as well), so a card can come that much later than in English, and speaker labels are rougher. The grey text of what is being said still keeps up with the voice.
- **English only for now:** the notes on numbers that don't add up, and podcast mode's Suggest Edits and Chapters.
- **French, German, Japanese, Korean and Spanish are the newest and the least tried.** Their cards, map and recap were checked on made-up discussions. Transcribing speech has so far been checked only for Japanese, read by a computer voice.

## Using the Mac app

### During a session

- **Cards:** Theseus looks for checkable claims every 15 to 20 seconds while people talk. A card usually arrives 10 to 40 seconds after the claim, with a verdict (supported, mixed, disputed) and its sources. Hide a card you don't need; **All Cards** brings it back.
- **Card frequency:** The menu beside **Cards** changes the [level](#card-levels) at any time. Claims that weren't checked are listed under **Worth Checking**; press **Check** on one to look it up.
- **Ask Theseus:** Hold **⌃⌥Space** while you speak and let go to send, say "Hey Theseus, …", or type in the field under the cards (**⌘K**). A general knowledge question is answered at once, and the card says there was no web search; anything else is searched first.
- **Map:** It builds itself as you talk. A new topic shows within about 15 seconds, and a point about half a minute after it is argued. A blue outline marks what is being discussed, and other topics fold to `+N`. Click a point for its summary, the line it came from and its card; a small symbol marks the points that have a card, and ✓, ✗ or ± a point whose own claim was checked. Drag to pan, pinch to zoom, **Zoom to Fit** (⌘0).
- **Reasoning notes:** On **Eager** only. A purple note beside the cards names the step that doesn't follow and quotes it, and the point gets a purple mark on the map. Dismiss any you don't find useful, or turn notes off in Settings.
- **Microphones:** Settings → Microphones. With one shared microphone, voices are told apart on your Mac as Speaker 1, Speaker 2, … (up to 4). With an audio interface, each person's microphone is transcribed on its own. Click a name in the transcript to rename it.
- **Status:** The line under the cards shows what the microphone is doing, and "Researching" or "Answering" while a card may be on its way.

### Afterwards

- **End (⇧⌘E):** Stops listening, tidies the map and shows the recap. Press it when you finish: quitting without it skips the final tidy. **Listen** continues the session later.
- **Recap (⌘R):** One screen per session: the central question, each topic and the topics grouped under it with what was agreed, contested and open, and every checked claim. **Copy as Markdown** for notes.
- **Past sessions:** The sidebar lists them by day, under your [projects](#projects). Search, click to reopen, right-click to rename, add to a project or delete.
- **Share:** In the recap, the Session menu, or by right-clicking a session: AirDrop the whole session to your iPhone or another Mac and continue it there.

Sessions are stored in `~/Documents/Theseus Sessions/`, and projects in `~/Documents/Theseus Projects/`. Relaunching within 30 minutes of the last line carries on the same session. Otherwise a new one starts, and pressing Listen on a past session continues it.

## Projects

*Mac only.* A project groups sessions that belong together: a podcast's episodes, or a group that meets every month. It collects the subjects they come back to, and you can ask about any of them and see who said what and when. A session is in one project at most, and doesn't need one.

![A project's page: its themes, a quote opened at its moment, the checked evidence, and questions asked about earlier episodes](images/projects-demo.gif)

*A made-up podcast with eight episodes: two of its themes, a quote opened at its moment, the evidence checked, and questions asked about earlier episodes.*

**Make one:** press **+** beside **Projects** in the sidebar, or File → **New Project…**.

**Put sessions in it**, any of these ways:

- **Add Sessions…** on the project's page lists the sessions that aren't in a project yet.
- Press **Listen** or **Record** on the project's page: the new session is in the project.
- Drag a session onto the project in the sidebar, or right-click it → **Add to Project**.
- Choose the project in the session's outline sheet.
- **Import Recordings…** on the project's page, or drop audio files on the page or on the project in the sidebar: see [Import a recording](#import-a-recording).

**Themes** are what the page opens on. A theme starts when a second session returns to a subject, and the one discussed most recently comes first. Each one shows:

- **Where it stands,** in a sentence or two written only from the words quoted below it.
- **What Was Said:** each point, the sentences it was made in and who said them, and a button that opens that moment.
- **Left Open:** questions the maps still have open.
- **Evidence:** cards checked in those sessions, with the date.

When you end a session, Theseus compares it with the earlier ones, which takes about a minute and never holds up the recap. Until a session has been compared, the line under the project's name says so, and Theseus tries again when you open the page. It never starts while you are listening.

**Sessions** lists the sessions with their themes. Press **…** beside one to choose what the project remembers: turn off **Remember This Session**, or a single topic under **Topics to Remember**. What is left out no longer shows in themes or in answers. The session itself is unchanged, and you can turn it back on.

**In the recap,** **Connections to Earlier Sessions** shows each subject the session came back to, with a button to the moment in each session. **Remove** takes a wrong one out of the themes and the map as well, and Theseus won't add it again. **Undo** brings it back while the recap is open.

**On the map,** a topic that belongs to a theme says where else it came up, such as **Also in Ep 2, 5**. Click the topic for what was said there, in the last two if there are more, and a button to each moment. This shows once a session has ended and been compared. While you are talking, only a topic you took over from **Left Open in Earlier Sessions** shows it.

**Evidence** lists every card with sources from the project's sessions, under the theme it came up in, with the date it was checked. Click one to see the whole card and its sources. Cards that belong to no theme come last.

To take a session out, press **…** → **Remove from Project**, or right-click it in the sidebar. Deleting a project moves the project and its answers to the Trash; its sessions stay in your list.

**A project also helps before, during and after a session:**

![A new session's outline with questions left open earlier, a claim that was checked in Episode 2, a topic on the map that also came up in Episode 4, and a recap that lists connections to earlier sessions](images/projects-session-demo.gif)

*The same made-up podcast. First a new session's outline, then a claim that already has a card, the map of an episode that has ended, and the recap of another. The claim and the map were written by hand for this demo.*

**Before you start,** a new session's outline sheet has **Left Open in Earlier Sessions**: questions the maps of earlier sessions still have open, the newest first. Press **Add** to put one in the outline. Once you start talking, it shows on the map as a topic to come.

**When a claim was already checked** in an earlier session, Theseus can show that card under **Worth Checking** instead of looking it up again. The line says when it was checked, such as **Checked in Ep 2 · Oct 20**. Click the headline for the whole card, or press **Check Again** to look it up now. Theseus does this only when it is sure the claim is the same and about something that is over: it names a past year, is in the past tense and has the same words. So you will rarely see it. Every other claim is checked as usual, and so is every claim in a language other than English. On **Quiet** and **Off** it never shows.

**Ask about earlier sessions:**

- **On the project's page:** type in **Ask About This Project** (**⌘K**). Answers come only from what was said in the project, without a web search, and stay on the page under **Your Questions**, below the themes.
- **During a session in the project:** ask as usual, such as "Hey Theseus, what did we say about rent caps in episode 2?".
- **Without asking:** when someone says "last time you argued…", a card marked **From earlier** can show that moment. It counts as one of the 3 checks Balanced makes in 10 minutes, and never shows on **Off** or **Quiet**. Asking works on every level.

Buttons such as **Ep 2 · 14:20** open that session at that line. While you're listening, a button shows what was said there first, because opening another session stops listening. Titles that start with "Episode 2" or "Ep 2" give the button its number; others show the date.

**To go back,** press the back arrow at the left of the toolbar (**⌘[**, or View → **Back to Project**). It shows when you opened a session from the project's page, and stays while you follow more of these buttons. The page is as you left it: the same theme or tab, scrolled to the same place. The arrow goes away once you use it or pick something else in the sidebar.

Every quote on a card is checked against the transcript. When nothing is found the card says so, and says when part of a session couldn't be read, which happens when Claude declined a passage or there was no connection. Theseus looks through topics and main points, so it can miss a passing remark. An answer takes about 3 to 7 seconds and costs 1 to 4 cents.

A project can hold sessions in different [languages](#language). During a session, answers are in that session's language; on the project's page, they are in the language you ask in. Quotes stay as they were said. A theme is written in the language of its newest session. Projects in Chinese are new and have only been checked without real conversations, and in the other experimental languages they have not been tried yet.

When you name a speaker, the people of the project are offered.

## Import a recording

A discussion you recorded earlier, such as a voice memo or a podcast episode, becomes an ordinary session: the transcript with speakers, the argument map, the recap and a list of claims worth checking. It is Mac only; share the session to open it on your iPhone.

1. **Add it.** Press **Import Recordings** (the waveform with a plus) above the sidebar, **Import Recordings…** in an empty session, or **⇧⌘I**, and choose one or several audio files (hold **⌘** to choose more than one). Or drag the files onto the Theseus window, or right-click a file in Finder and choose **Open With → Theseus**. Theseus never becomes the app that opens your audio files by itself.
2. **Check the sheet.** It shows the title and when it was recorded, which you can change, the [language](#language) spoken in it, and about how long it will take and cost. The date matters: claims are checked as of that day. Everything in the sheet is in one language, so import recordings in another language separately.

   With [projects](#projects), it also has the project the sessions go in. It starts on the project whose page you are on, or the one you dropped the files on in the sidebar.

   <img src="images/import-sheet.png" alt="The import sheet: title, recorded date, length, language, project, and the likely time and cost" width="480">

3. **Press Import.** The box at the bottom of the sidebar shows how far it is and how long it has left. Click it for the list of all imports, with the project each goes in, and **Pause**, **Cancel**, **Open**, **Try Again** and **Remove**.

![A recording is dropped on a project, named and imported. The list shows its progress, and it opens on its recap when it is ready](images/import-demo.gif)

*A made-up episode of four and a half minutes, read by computer voices and imported into a project. The import itself is shown faster than it ran.*

What to expect:

- **Keep working.** Imports run one at a time in the background. You can open other sessions, or open one that is being imported to read its transcript while the map fills in. It can't be recorded into, or asked anything, until it is ready.
- **Listening comes first.** When you press Listen, imports pause, and they go on when you stop.
- **Close the window** and imports go on; click Theseus in the Dock to bring the window back. **Quit** and they carry on where they were when you open Theseus again. The Mac doesn't fall asleep by itself while it imports, but closing the lid still pauses the work.
- **One notification** tells you when everything is ready. A finished import opens on its recap.
- **It goes in its project when it is ready,** in its place by the day it was recorded, and Theseus compares it with the other sessions there. Several imports into one project are compared once all of them are ready, oldest first. Until then, right-click the unfinished session → **Add to Project** to send it to another one. **Add Sessions…** lists it only once it is ready.
- **Claims aren't checked for you.** They are listed under **Worth Checking**, and each one you press **Check** on costs about 7 cents, as in a live session.
- **If something goes wrong,** the list says what. A lost connection is waited out. A missing key, no credit, a file that was moved or one with no speech stops that import until you press **Try Again** or **Remove**.
- **Your file is only read.** Theseus doesn't copy, change or upload it. Cancelling moves the unfinished session to the Trash and leaves the recording alone.

It works best with clear speech and up to 4 voices. English is tried on real discussions. The other languages are experimental: an import in Chinese has only been checked with computer voices, and in the five newer languages it has not been tried yet. Voices are told apart as Speaker 1, Speaker 2, …, and about one line in seven gets the wrong one. Click a name in the transcript to rename it.

## Podcast mode

Podcast mode records a session on the Mac while Theseus listens, and afterwards makes the recording an episode you can upload: trimmed, at the loudness podcast apps expect, and with the false starts cut if you want. It is Mac only.

Theseus is not an audio editor. It gets a recording ready to upload and leaves real editing to other apps, which can open the untouched original.

![The Export Episode sheet on a made-up interview. Suggest Edits finds six false starts. One is played as recorded and with the cut, adjusted and cut, and the episode is saved.](images/podcast-mode-demo.gif)

*Suggest Edits on a made-up interview of three and a half minutes. It finds six false starts. The fourth is chosen and played as recorded, then with the cut. Its end is moved a word earlier and back, it is cut, and the episode is played across the cut and saved. The search and the listening are shown faster than they ran.*

### Turn it on

Open **Theseus → Settings… (⌘,)** and turn on **Podcast mode** under Podcast. Until then nothing about recording shows anywhere in the app.

A recording takes about 0.5 GB of disk space per hour for each microphone.

### Record

While podcast mode is on, the toolbar button reads **Record**. Press it and talk. Cards, the map and the transcript work as usual, and the microphone is saved as well.

| What you see under the cards | What it means |
|---|---|
| Recording 12:34 | Audio is being saved. The time counts everything recorded in this session. |
| Recording, but no sound (orange) | The microphone is silent. Check that the right one is chosen in Settings → Microphones. |
| Not recording: … (red) | Audio is not being saved, with the reason. Theseus keeps trying. |

Things worth knowing while you record:

- **The recording comes first.** It does not depend on speech recognition or on Claude, so it carries on if either fails.
- **It is saved as you go.** If the app crashes or the Mac loses power, what was said up to then is kept.
- **Takes.** Pausing ends a take, and recording again starts a new one. So does continuing the session another day. If the microphone is unplugged, Theseus carries on with the Mac's default microphone in a new take. The takes are joined when you export, with a short fade where they meet.
- **Several microphones.** With an audio interface, each person's microphone is kept on its own channel in the original. The exported episode mixes them into one.
- **The app's own sounds are silent** while recording, so they don't end up in the episode.
- **The Mac won't go to sleep by itself** while recording.
- **Storage.** Recording won't start with less than 1 GB free. Theseus says so and tells you how to listen without recording.

Press **End (⇧⌘E)** when you finish, as for any session.

### Open Export Episode

**Export Episode…** is in the **Session** menu, in the recap, and in the menu you get by right-clicking a recorded session in the sidebar. It is unavailable while that session is still recording: pause or end it first.

The sheet first joins the takes into a working copy ("Preparing the recording…"). This takes about a second for half an hour of audio.

### Listen and trim

- **Play Episode** (or the Space key) plays the episode as it will be saved, with your trim, loudness setting and cuts, from the red playhead. The line beside the button says so, with how many sections are cut and how long the episode is. A section that is cut is grey and hatched on the waveform, and the playhead jumps over it.
- **Click the waveform** to put the playhead there. The time beside the play button shows where it is to a tenth of a second. The **left and right arrow keys**, or the two arrow buttons, move it by a tenth of a second, and by a whole second with Shift. If the episode is playing, it carries on from the new place.
- **Zoom** with the two magnifier buttons, by pinching, or by scrolling up and down on the waveform. Zooming in goes around the playhead. Scrolling sideways moves along the recording, and the view follows the playhead while it plays. **Whole Episode** shows everything again. The ruler along the top gives the time.
- **Trim** by dragging the dark handle at either end of the waveform, or with the **Start** and **End** steppers, which move by half a second. What is outside the handles is left out of the episode.
- The sheet can be made larger: drag its edge.

Changing the trim, the loudness switch or a cut stops playback. Press Play again to hear the result.

### Even out loudness

This switch is on to begin with. It turns loud moments down and sets the whole episode to −16 LUFS, the level podcast apps expect, so your episode is neither quieter nor louder than the others in someone's queue.

The waveform shows the episode as it will sound, so switching this on and off shows what it does.

It works on the episode as a whole. Someone who sits far from the microphone is not turned up on their own.

### Suggest Edits

Suggest Edits finds false starts: places where someone breaks off and starts the sentence again, or stumbles a sentence or two into a point and takes it again from the top.

1. Press **Suggest Edits**. The recording is transcribed on your Mac, then the transcript is sent to Claude. Three and a half minutes took 14 seconds and 25 minutes took about 45 seconds in our tests.
2. The suggestions are listed on the left. Each is a line of talk with the words that would go struck through, so you can read what stays around them. Under it are its number, whether it is **Suggested** or **Cut from the episode**, where it is and how long it is. On the waveform a suggested stretch is orange, and one that is cut is grey and hatched.
3. Choose a suggestion by clicking it, or with the up and down arrow keys. The waveform zooms to it, and the panel on the right shows it in full.
4. **Listen to it both ways.** **Original** plays that place as it was recorded, with the struck-through words. **With Cut** plays the same seconds without them. The line under the buttons and the line beside the play button say which you are hearing, and the playhead runs through the shaded stretch or jumps it. **Either side** sets how much talk plays before and after: 3, 6 or 10 seconds. The O and W keys press the two buttons.
5. Press **Cut** (or the C key) to take the stretch out. The row and the panel now say **Cut from the episode**, the stretch turns grey and hatched, and the episode gets shorter. **Put Back** puts the words back. To keep a suggestion's words, leave it as it is.

A suggestion does nothing until you press Cut on it. **Play Episode** always plays the episode as it stands: suggestions you have cut are skipped, and the rest are played as recorded. There is no "cut all".

**Words under the waveform.** When the waveform shows about 24 seconds or less, the transcribed words are written under it where they are heard, and the ones a suggestion takes out are struck through. They are heard by machine and can be wrong. A dotted line under a word means the recognizer was unsure of it, and a wrong word in a row doesn't mean the cut is wrong, so listen. Suggestions found by version 1.0 have no words saved: press **Show Words** and the recording is transcribed again on your Mac. Nothing is sent and nothing is charged.

**What it suggests.** Only obvious restarts, between 2 and 60 words and at most 30 seconds long. Every suggestion is checked against the transcript before you see it: the words must be there, and the talk straight after must say them again. A phrase that was already said in full just before is being repeated, and is left alone.

**What it leaves alone.** Filler words, pauses, repetition for emphasis, corrections of a fact or a word, tangents, and one person cutting in on another. These are part of the talk, and it is told not to suggest them.

**What it can get wrong.** Now and then a suggestion takes a word too many, or a short remark from the other person that sits inside a restart. Nothing checks for that but you: read the struck-through words, listen both ways, and move an edge or leave the suggestion alone.

**What it misses.** When it isn't sure, it suggests nothing, because cutting something good is worse than leaving a stumble in. So it misses some false starts, mostly short ones, and two runs on the same recording can differ by a few.

**Listen before you cut.** A cut starts and ends in the quiet between words where there is any, and each join gets a short fade. Where people talk fast and the words run together, the edge comes from the speech recognizer's timing, which can be a syllable out. **Original** and **With Cut** let you hear that before you decide.

**Move an edge that is nearly right.** With a suggestion chosen, drag either edge of its shaded stretch on the waveform, or use the **Starts** and **Ends** arrows in the panel, which move the edge a word at a time. A dragged edge settles in the quiet before a word when it comes close to one; zoom in to place it more finely. The struck-through words and the length follow, the suggestion is marked **Adjusted**, and the edges are saved with your choice and used in the export. **Reset to Suggested** puts them back. Without the recording's words (see **Show Words** above), the arrows move from one pause to the next and the struck-through text stays as it was suggested.

**You can't add a cut of your own.** For that, use **Show Original in Finder** and an audio editor.

**The messages you may see:**

| Message | What to do |
|---|---|
| Add a Claude API key in Settings (⌘,) to use this. | Suggest Edits needs your key. Recording and exporting don't. |
| No false starts found. | Nothing to do. The recording may still have some it wasn't sure of. |
| Couldn't suggest edits: … | Press **Try Again**. Nothing was changed. |

### Save the episode

Press **Export…** and choose where to save. The episode is an M4A file (AAC, 160 kbit/s, 48 kHz), named after the session.

A bar shows progress. If you cancel, no half-written file is left behind. When it is done, **Show in Finder** takes you to the file, and **Export Again…** saves another version, for example with a different trim.

### Chapters

Apple Podcasts and Spotify can show chapters when the episode's description has a list of times and titles in it. **Chapters…**, at the bottom of the Export Episode sheet, makes that list from the topics on the session's map:

```
00:00:00 City Trees and Summer Heat
00:14:20 Who Pays for Watering?
00:31:05 Paris and Its Schoolyards
```

1. Trim the episode and make your cuts first. The times fit the episode as it stands now, so if you change the trim or a cut later, open Chapters again and copy the new list.
2. Press **Chapters…**. The first time, the recording is transcribed on your Mac to find where each topic starts, which takes about a minute for an hour of talk. After Suggest Edits or Show Words it is ready at once.
3. **Check the titles.** They are the map's names for the topics, so a name can be misheard, and one that made sense on the map may not to a listener. Click a title to change it. The minus button removes a chapter, and the one before it then runs on.
4. **Copy** the list, or **Save…** it as a text file named after the episode.

**Done** keeps your changes with the session, **Cancel** forgets them, and **Reset to Suggested** goes back to the map's own titles and brings back the chapters you removed.

**Where to paste it.** Paste the list into the episode's description where you publish it, as plain text with one chapter on each line. Spotify can take a few hours to show them. If your show is hosted somewhere other than Spotify and the chapters don't appear there, enter the same list in your host's chapter editor.

**What Apple and Spotify need.** The first chapter has to start at 00:00:00, and there have to be at least three. Spotify also wants them in order and at least 30 seconds apart. The list always fits this, except that a short episode, or one that stays on a single topic, may not have three topics. The sheet says so when that happens.

**What it can get wrong.** A chapter can start a few seconds before or after the moment the topic really changes, so play that place if it matters. A topic discussed for less than about two minutes usually joins the chapter before it. The button is unavailable when the session's map has no topics.

### What it costs

Recording, trimming, loudness, chapters and exporting are free: they run on your Mac.

Suggest Edits uses your Claude API key. It cost 4 cents for three and a half minutes and about 20 cents for 25 minutes in our tests. The suggestions and your cuts are saved with the session, so opening the sheet again does not ask Claude again. If you record more in that session, the old suggestions no longer fit: they are discarded and you can ask again.

### What leaves your Mac

- **The audio never leaves your Mac.** It is recorded, transcribed, trimmed and exported there.
- **Suggest Edits sends a transcript of the recording to Claude**, and nothing else. It is sent when you press the button, not before.
- **Chapters send nothing.** They are made on your Mac from the map the session already has.
- **Sharing a session** with AirDrop sends the transcript, cards and map. It does not include the recording.

### Where things are kept

Each session is a folder in `~/Documents/Theseus Sessions/`. Its recording is in the `audio` folder inside:

| File | What it is |
|---|---|
| `take-01.caf`, `take-02.caf`, … | The recording as it came from the microphone (24-bit, 48 kHz), one file per take. |
| `suggested-edits.json` | The suggestions, which ones you cut, and any edges you moved. |
| `words.json` | The recording's words and when each is said, for showing them under the waveform and timing the chapters. Made on your Mac. |
| `chapters.json` | The chapter titles you changed and the chapters you removed. |

**The original is never changed.** Trimming, loudness and cuts apply only to the exported copy. **Show Original in Finder** opens this folder, so you can edit the takes in another app such as Audacity.

### Limits

- Mac only. The iPhone app does not record, and a session sent from the iPhone has no recording to export.
- English only: Suggest Edits and Chapters don't work on a recording in another [language](#language) yet.
- The episode is one mixed track. Separate tracks per person are only in the original.
- Suggest Edits finds false starts and nothing else: it does not remove filler words, shorten pauses or reduce noise.

## Using the iPhone app

<img src="images/iphone-demo.gif" alt="A chat on the iPhone: the topic on top, claims being researched, cards arriving, then the recap, the map and the cards" width="300">

*A made-up chat, shown faster than it ran: the current topic with its points, cards as they arrive, and then the recap, the map and the cards of the saved chat.*

- **Live screen:** The current topic on top with its latest points (**Show All Points** opens the rest), cards newest first, then earlier topics. Cards stay on screen until the chat ends. **Pause** stops the microphone and the checking until **Resume**; **End** finishes the chat.
- **Ask:** Hold the wide button while you speak and let go to send, say "Hey Theseus, …", or tap the keyboard button to type.
- **Card frequency:** Choose Off, Quiet or Balanced in Settings. **4 to Check** beside **Cards** takes you to the claims that haven't been checked.
- **Past chats:** Home lists them by day, with search. Each opens on its recap, with Map, Cards and Transcript tabs; tap a speaker to rename them.
- **Share, Continue:** **Share Session** sends the whole chat to your Mac with AirDrop. **Continue This Chat** picks up any saved chat, including one sent from the Mac.
- **Projects:** They are on the Mac only. A card from a session in a project shows which earlier sessions it comes from, but can't open them.
- **Interruptions:** A call or Siri pauses listening; it resumes by itself, or tap **Resume**.

Chats are stored in the app's Documents folder (visible in the Files app).

## Privacy

- **Audio** is never sent to Claude. It isn't stored unless you turn on podcast mode on the Mac, which keeps recordings in the session's folder on that Mac. Sharing a session doesn't include them. Suggest Edits transcribes a recording on the Mac and sends only the transcript.
- **Earlier sessions of a project:** a question about them sends Claude a list of the project's topics and main points, and then the lines that matter. Nothing is sent for a session that isn't in a project.
- **The transcript** is sent to Claude with each request. Transcripts are saved as plain text files: on the iPhone they show in the Files app and go into device backups.
- **Notifications:** on the iPhone, a card's text shows in a notification when another app is in front.

## Cost

Theseus uses your own Claude API key. Checking a claim on Claude Opus 5.5 is most of the bill, at about 7 cents a claim, mostly for the web search results it reads. The map and the claim spotting run on Claude Haiku 5.5 and cost about 30 cents an hour together on the Mac.

- **Quiet:** about $0.30 an hour, plus about 7 cents for each claim you check.
- **Balanced:** about $1.50 an hour, measured on a 54-minute debate, plus the claims you check yourself. An hour that uses every check it is allowed comes to about $1.75.
- **Eager (Mac):** about $2 to $3 an hour in a talk full of claims.
- **A question about a project:** about 1 to 4 cents.
- **Comparing a session with the earlier ones of its project:** about 7 cents each time, when it ends or is added.
- **Importing a recording:** about 17 cents for an hour of audio, without checking any claims. The sheet shows an estimate first.
- **Suggest Edits (podcast mode):** about $0.20 for a 25-minute recording, each time you press it.
- **iPhone:** about $0.30 to $0.80 for a 20-minute chat. Unprompted cards stop at $2.50 in one chat; Ask and **Check** still work.

## Known limits

- **Speaker labels are approximate**, and speech recognition can mishear names and numbers.
- **A verdict is the model's judgement.** Each card's links come from that card's own web search, but Theseus doesn't check that a page says what the card says. Open the sources for anything that matters.
- **Themes can be wrong.** A connection between two sessions can be described loosely. The quotes and the buttons under each theme show what was really said. **Left Open** can list a question from the same topic that is about something else, or that a later episode answered.
- **Projects remember topics, not every word.** A passing remark in an earlier session may not be found.
- **English, and six experimental languages.** See [Language](#language) for the list and what differs in them.

The full list is in the [design notes](design.md#known-limitations).
