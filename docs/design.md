# Theseus design notes

How the app behaves and why. For building and testing see [DEVELOPER.md](../DEVELOPER.md). For results, open issues and next steps see the plan, [Theseus: where we are and what's next](https://claude.ai/artifact/Sft2okkET4Tnq3xKUtpShF).

## Argument map

A standard argument-mapping structure, adapted for live speech:

- **Central question** (root): from your outline if you give one, otherwise inferred and refined. It must cover the whole discussion, in at most 15 words.
- **Topics** (threads) under the root, then **claims** with **For** (green) and **Against** (red) children. Rebuttals can nest under a for or against point.
- **Open questions** (teal) and **gaps** (yellow, dashed): important points nobody has raised yet, such as a missing counterargument.
- **Status** on claims: agreed, contested or unresolved.
- **Evidence badges:** `?` checkable but unchecked, `✓` supported, `✗` disputed, `±` mixed. A card that checks a claim updates its badge, and `?` claims are offered to research as candidates.
- **Drift:** each topic is on track, a tangent (dashed orange) or off track (faded, tagged). Off-topic talk is kept, not dropped.
- **Now:** the node being discussed is outlined and kept in view.

### Short-term and long-term memory (v0.2)

- **Live step (Haiku, about every 40 s):** first *routes* the new lines (continue the active topic, switch back to an earlier one, start a new one, or a tangent; a distinct subject held for a while counts as new). Then it edits **only the active topic**, seeing the last ~400 words, that topic's subtree, and every other topic as one line with a rolling summary. At most 2 new nodes per step, 6 top-level topics.
- **Topic merger (Haiku):** when the talk leaves a topic, every ~10 minutes on a long one, or sooner once a topic is over ~14 nodes, it tidies that topic using only what was said on it. It folds minor detail and duplicates into a parent (kept in an archive with an alias, shown under "N related points folded in" when you click the node), moves misplaced nodes, shortens labels, sets status, adds up to 2 gaps, and can **split** a topic that holds two subjects. Its budget is about 10 visible nodes per topic.
- **Global tidy:** every ~10 minutes, or sooner with many topics. It sees only the one-line topic outline, groups or reorders topics and keeps the central question current.
- **Edit log:** every change goes to `map-edits.jsonl` with the node before and after.
- **View:** the active topic is open and others fold to `+N`. The camera follows the active topic with about 20 s of hold, so a one-line aside doesn't move it, and it never moves within 15 s of you touching the map.

## Cards

| Question | Default | Where to change it |
|---|---|---|
| Cards on screen | 4 at once, pinned first then newest. Proactive cards fade after 90 s unless pinned; answers to direct questions stay until dismissed. The clock icon shows every card. | Settings |
| How proactive | A cheap Haiku check looks for one claim worth a card, then Opus researches it. **Balanced:** a check at most every 30 s, after 25+ new words. **Quiet:** 75 s / 50 words. **Eager:** 20 s / 15 words. **Off:** direct questions only. A hedge like "don't quote me" triggers a check within ~10 s. | Toolbar picker; `Proactivity.pacing` in `Models.swift` |
| Card budget | At most 2 (Quiet), 4 (Balanced) or 7 (Eager) unprompted cards per 10 minutes. | `Proactivity` in `Models.swift` |
| Research depth | 2 web searches per proactive card, 3 per direct question. | `Session.swift` |
| Wake phrase | *hey / hi / ok* + *Theseus* (and mishearings like "thesis"). With fewer than 3 words after it, Theseus waits 12 s for the question. **⌃⌥Space** is the reliable path. | `wake` regex in `Session.swift` |

## Past sessions and recap

Every session saves itself as it goes, including a small `summary.json` index entry (title, date, length, card count, central question, topic names). The sidebar reads only those, so it stays fast with many sessions. Reopening a session restores it as it ended; pressing Listen continues it.

The recap is built from the map and cards with no model call: central question, each topic with its summary and its agreed / contested / unresolved / unexplored points, outline topics never discussed, and every checked claim with its verdict and source. `Recap.swift` has no AppKit in it so the iOS app can share it.

## Known limitations

1. **No speaker labels.** With one shared mic the map can't say who claimed what, which causes most wrong-speaker nodes. Options are written up in the plan.
2. **Speech recognition** mishears names, jargon and crosstalk.
3. **Evidence quality.** URLs are checked against the search results, but not whether the page supports the card. "Supported" or "disputed" is the model's judgement, and contested science often comes back "mixed".
4. **Latency.** A proactive card lands roughly 10 to 40 s after the claim.
5. **Central question drift** on long talks, and split topics are sometimes re-nested.
6. **English only, one window.** iOS is a separate design.
