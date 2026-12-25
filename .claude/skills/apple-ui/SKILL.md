---
name: apple-ui
description: Apple's interface guidelines as Theseus applies them, for the Mac and iPhone apps. Use for any change to what people see: views under Sources/Theseus, Sources/SharedUI or iOS/App, toolbars, menus, sheets, cards, the map, colours, spacing, icons or labels, and when asked to review or polish the UI.
---

# Apple UI for Theseus

The goal, in the owner's words: simple, native, clean and consistent on both devices. Not artistic, but pleasant.
When unsure, use the plainest system control and add nothing to it. Targets are macOS 27 and iOS 27 (Liquid Glass).

## 1. Read the source first

Read the page that covers what you are changing. Adding `.md` to a guidelines address gives plain text.

| Changing | Page |
|---|---|
| Toolbar, window title | https://developer.apple.com/design/human-interface-guidelines/toolbars |
| Bars, glass, sheets on the current systems | https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass |
| Buttons, touch targets | https://developer.apple.com/design/human-interface-guidelines/buttons |
| Spacing, alignment | https://developer.apple.com/design/human-interface-guidelines/layout |
| Colour, dark mode | https://developer.apple.com/design/human-interface-guidelines/color |
| Text sizes | https://developer.apple.com/design/human-interface-guidelines/typography |
| VoiceOver, contrast, motion | https://developer.apple.com/design/human-interface-guidelines/accessibility |
| Sheets | https://developer.apple.com/design/human-interface-guidelines/sheets |
| Lists and tables | https://developer.apple.com/design/human-interface-guidelines/lists-and-tables |
| Search fields | https://developer.apple.com/design/human-interface-guidelines/search-fields |
| Menus and shortcuts | https://developer.apple.com/design/human-interface-guidelines/menus |

## 2. Rules

**Bars**
- [ ] Use the system's toolbar, and `safeAreaBar` for a custom bottom bar. No backgrounds, borders, tints, padding, sizes or shapes of your own on bar items: the system draws them.
- [ ] At most three groups. Put a fixed spacer between buttons with text, or they merge into one bubble.
- [ ] One prominent button at most (Listen on the Mac). Prominent means the one main action, never "this is on".
- [ ] Status, pickers and text fields are not toolbar items. They belong to the panel they act on.
- [ ] On the Mac, every toolbar item is also a menu command, with its shortcut. The shortcut shows in the menu and tooltip, not in a placeholder.
- [ ] The window title is short and is not the app's name.

**Controls**
- [ ] Every button gets a `Label`, even when only the icon shows, so VoiceOver and tooltips have words. On the Mac add `.help`.
- [ ] Something you can press is a `Button` with a pressed look, not a tap gesture.
- [ ] Touch targets on the iPhone are at least 44 x 44 pt, also when the symbol is small.
- [ ] Anything behind a hover, long press or swipe is also in a visible or menu place.
- [ ] Deleting something for good, or removing the key, asks first. Ending a chat doesn't: it can be continued.
- [ ] Buttons, menus and section headers use title-style capitals ("Show All Points"). No forced uppercase. A command that needs more input ends in "…".

**Text, colour, space**
- [ ] System text styles only (`.headline`, `.subheadline`, `.caption`), no fixed sizes. Fixed geometry scales with `@ScaledMetric`.
- [ ] Colour goes on the symbol. Words stay primary or secondary. Never colour alone: pair it with a symbol whose shape changes.
- [ ] System colours, so dark mode and increased contrast work. Red is for errors and deleting.
- [ ] Spacing from `Space`, corners from `Corner`. Text never touches the edge of its container.
- [ ] Nothing moves when a state changes: give status a fixed place.
- [ ] Glass is for controls that float over content, not for cards or panels.
- [ ] Animations go through `Animation.unlessReduced`.

**Sheets**
- [ ] The Mac has its buttons at the bottom, the iPhone in the sheet's toolbar. Done or Save confirms, Cancel leaves without changing anything. Settings-like content is a grouped `Form`.

## 3. This project

- Shared look: `Sources/SharedUI/Style.swift` (spacing, corners, colours, status symbols) and `CardParts.swift` (card header, frame, status labels, the placeholder for a card on its way). If both apps show it, it goes there once.
- Mac panels (cards, map, transcript) all use `PanelHeader`.
- The central question appears once: the map's header on the Mac, the recap on the iPhone.
- The iPhone is portrait and cards first. Don't push the cards down.
- Developer-only UI goes behind **Show developer tools** in Settings.
- The transcript is a plain pane in the `HSplitView`. Don't turn it into `.inspector`: on macOS 27.0 that window's layout never settles and the app crashes. Retest on a later system before trying again.

## 4. Mistakes found in the v0.5 audit

Don't bring these back:

- Bordered buttons with hand-set padding inside the toolbar, which made cramped double bubbles (End, Balanced).
- Seven kinds of things in one toolbar: buttons, a picker, a text field, a status dot and a meter.
- Filling the Listen button red while listening. The symbol and word already say it.
- The central question shown three times on one screen.
- An overlay that covered content to say "listening for your question".
- Status as a coloured dot only.
- A hidden gesture as the only way to type a question, hide a card or close a detail.
- Icon buttons with no label, and targets under 30 pt on the phone.
- 11 and 13.5 pt fixed fonts that ignore the reader's text size.
- The same card drawn by two sets of code that drifted apart.

## 5. Before you finish

1. Run `make build`, `make ios` and `make test`.
2. Take screenshots of every screen you touched, on **both** apps, in **light and dark**. No paid calls are needed:
   - Mac: `"$(tools/build-label.sh path)/Contents/MacOS/Theseus" --env-file <empty file> --library <temp dir> --open <copy of a run> --record-frames <dir> --appearance dark`, with `--show recap|outline|settings|ask|researching` or `-showTranscript YES`. Stop it with `kill <pid>`, then check that `<dir>/crash.txt` doesn't exist. The window is in the background, so its toolbar is drawn greyed out; that is how macOS shows any window that isn't in front.
   - iPhone: a debug build in the Simulator with `-showLive <run copy>`, `-openLatest recap|map|cards|transcript` or `-showSettings`, and `xcrun simctl ui <device> appearance dark`.
3. Look at them critically: cramped text, uneven margins, cut-off words, things that don't line up, low contrast.
4. Save the good ones with `make keep` (DEVELOPER.md, "Keeping demos and runs").
5. Check the list in section 2 again, and say in your report what you saw on screen and what you only compiled.
