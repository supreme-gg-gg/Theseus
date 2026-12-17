# Theseus v0.1: next steps plan

Dec 2026. **Superseded** by [Theseus: where we are and what's next](https://claude.ai/artifact/Sft2okkET4Tnq3xKUtpShF); kept for history. Copy of the Claude Doc at https://claude.ai/artifact/PJXFs1WKRFdsGbRRJ65sR4.

## Summary

The v0.1 build does what it was designed to do. Cards arrive, the map follows the talk, and runs are reproducible from the command line. The next phase is about making it usable for a long conversation, not adding features. Four themes follow from James's notes and the test runs:

1. **Measure before tuning.** Longer replays (30 to 60 minutes), cost and latency numbers in every run summary, and a simple way to compare two runs.
2. **Cost and latency.** The argument map is about three quarters of the cost and almost all of the slow calls. It regenerates the whole map every time. Making it incremental and moving it to a cheaper model is the biggest single win.
3. **Map scale and readability.** A long talk with many branches needs collapsing, a sense of which topic is active now, and summary nodes. Research shows this is a known hard problem with workable patterns.
4. **UI.** The map needs to be pannable and zoomable, the columns need room, and cards and map nodes should link to each other.

Everything below is a proposal for review. No code has been changed.

## Evidence from the test runs

All runs used Claude Opus 5.5 in step mode. Cost is estimated from the token counts at list prices ($4 per million input tokens, $0.20 cached, $20 output). Web search fees and cache-write premiums are not included, so the real figures are a little higher.

| Run | Talk length | Cards | Map nodes | Est. cost | Est. cost per hour of talk |
| --- | --- | --- | --- | --- | --- |
| Shapiro vs Destiny, balanced | 9.4 min | 2 | 28 | $1.23 | about $7.80 |
| Shapiro vs Destiny, eager, no map | 9.4 min | 5 | none | $0.30 | about $1.90 |
| Chomsky vs Foucault, balanced | 8.7 min | 1 | 33 | $1.02 | about $7.00 |

What the numbers say:

- **The map is the cost.** Turning the map off cut cost by about 75% even with more than twice as many research calls. Map output tokens (about 43,000 per 9 minutes) are the largest line item, because every update rewrites the whole map.
- **The map is also the latency.** Map calls had a median of 15 to 21 seconds and a maximum of 30 seconds. Research calls that decide not to make a card return in about 2 seconds.
- **Balanced is too quiet for a dense debate.** It made 2 cards where eager made 5, and missed checkable claims such as Qatar funding Gaza and Crimea being unrecoverable. Eager's extra cards were useful, not noise.
- **Quality problems seen:** one card with empty detail and no sources (sample, line 5); one low-confidence card with no sources (Chomsky vs Foucault). A card without sources should not be shown.
- **The map grows quickly.** About 30 nodes per 9 minutes means roughly 200 nodes for an hour. The current column layout is already cramped at 30.
- **Speech:** SpeechAnalyzer transcribed 77 seconds of audio in about 1 second. It misheard a proper noun ("Graz" as "grass"), which suggests feeding names from the outline in as context words.

What we have not measured yet: anything longer than 10 minutes, the delay between a claim being spoken and its card appearing, and Gemini at all (the key hit a quota limit).

## Tasks

These are clearly defined and ready to start. Each has a way to tell it is done.

### A. Measurement and testing

- **A1. Long replay clips.** Cut 30-minute and 60-minute replays from Shapiro vs Destiny and one other long debate with `make-replay.py`. Done when both run end to end headless without errors.
- **A2. Cost and latency in every summary.** Add estimated dollars (total and per hour of talk), cache hit rate, and per-call-kind median and p90 latency to `summary.md`. Done when every new run reports them.
- **A3. Card delay metric.** Record, for each card, the time between the line that triggered it and the card appearing (in real-time replay mode). Target to agree on: median under 10 seconds.
- **A4. Run comparison.** A `theseus compare runA runB` command that shows cards gained or lost, cost and latency side by side. Done when two runs of the same clip can be diffed in one command.
- **A5. Reference answer sheet for one clip.** James (or Claude, reviewed by James) marks the checkable claims in the 9-minute Shapiro clip. Runs are then scored on how many they caught and how many cards were wrong or unsourced. This is the accuracy number to trade against cost.

### B. Cost and latency

- **B1. Incremental map updates.** Instead of returning the whole map, the model returns a short list of edits (add node, attach to parent, mark resolved, rename). Expected to cut map output tokens by 80 to 90% and bring map calls to a few seconds.
- **B2. Cheaper model for the map.** Try Claude Haiku 5.5 ($0.10 / $0.50 per million) or Sonnet 5.5 ($2 / $10) for map updates. Keep Opus 5.5 for research. Compare on A5 and on map quality by eye.
- **B3. Effort per call kind.** Opus 5.5 defaults to medium effort. Try low effort for the "is there anything worth checking?" decision and keep medium or high for the research itself.
- **B4. Hide cards without sources.** A card with no sources or empty detail is dropped, or retried once. Small, and fixes the quality issue seen in two runs.
- **B5. Re-tune proactivity.** Make balanced closer to the current eager setting, and add a card budget (for example at most N cards per 10 minutes) so eager cannot flood.
- **B6. Keep the transcript prefix cache warm.** Check that cache hits stay high as talks get longer, and use the 1-hour cache lifetime for the stable part of the transcript if 5 minutes is too short between calls.

### C. Argument map

- **C1. Active topic.** The map marks which branch is being discussed right now, and older branches start collapsed.
- **C2. Collapse and expand.** Any branch can be collapsed to one line showing its title and how many points are inside.
- **C3. Topic segments.** When the talk changes subject (as at line 21 of the Shapiro clip, "Can we talk about Ukraine?"), start a new top-level section rather than attaching it somewhere deep.
- **C4. Node budget.** Cap visible nodes (for example 40). Beyond that, the model merges small siblings into a summary node.

### D. UI

- **D1. Pannable, zoomable map canvas** with fit-to-screen and a minimap.
- **D2. Resizable and collapsible columns**, and a focus mode that gives the map the whole window.
- **D3. Card to node links.** Clicking a card highlights the claim it checks on the map, and the reverse.
- **D4. Search and a timeline scrubber** for reviewing past runs: jump to a minute and see the map as it was then.

## Research items

Each item says what is known, what has and hasn't worked, and what I propose.

### R1. Building argument maps live with an LLM

**What exists.** Most work on argument mining with LLMs is offline: whole text in, graph out. A May 2026 paper notes that LLMs still struggle to do it end to end in one pass. The closest systems to ours are BCause (EMNLP 2025 demo), which shows a debate as both a timeline and a tree of positions with support and opposition, and a pipeline that mines arguments from X and Hacker News as they arrive. A 2024 DELITE paper turns meeting transcripts into maps but has a human curate the output, and keeps the original transcript snippet next to every generated node.

**What this suggests.** Nobody has a proven recipe for a live, single-pass map. Splitting the job helps: small incremental edits, with the source line kept on every node. Keeping the source line also lets the UI jump from a node to the transcript.

**Proposal.** Task B1 (edit operations) plus a line reference on every node. Test whether a cheap model can produce edits reliably before investing in the UI.

### R2. Keeping large maps readable

**What exists.** Argument-map research says plainly that large maps become hard to read, and that node text is long but essential (van den Braak et al. 2008; Khartabil, Wells and Kennedy 2016). The standard answers are focus plus context: expand and collapse level by level, and degree-of-interest trees, which expand around the node you care about and shrink the rest. Known pitfall: expanding in place is disorienting when nodes hold a lot of text. Kialo, the biggest real-world argument tree, limits claims to two sentences, uses a tree view with a breadcrumb path plus mini-maps, and found its radial sunburst view confusing for new users in deep discussions.

**What this suggests.** Short node labels (expand for detail), a breadcrumb of where you are, and a focus that follows the live conversation. Avoid radial or force-directed layouts.

**Proposal.** A left-to-right tree with one-line labels, a degree-of-interest focus that follows the active topic (C1), collapsed counts on closed branches (C2), and a minimap (D1).

### R3. Cheaper model mix

**What is known.** Current prices per million tokens: Opus 5.5 $4 in / $20 out, Sonnet 5.5 $2 / $10, Haiku 5.5 $0.10 / $0.50. Cached input on Opus is $0.20. Anthropic's own guidance is to first try the strongest model at lower effort before splitting work across models, because each model has its own cache.

**Proposal.** Run three versions on the same clip: Opus at low effort for everything; Opus for research with Haiku for the map; and Opus for research with Sonnet for the map. Score with A5 and compare cost per hour. My guess is that Haiku for map edits brings the total to roughly $2 per hour.

### R4. Latency budget for live use

**Question.** How fast does a card need to be to feel live? A card more than 30 seconds after the claim is probably too late in a fast exchange.

**Proposal.** Measure with A3 first. Then try streaming the card as it is written, and a fast first check ("is there a checkable claim here?") on a small model that starts the full research only when needed.

### R5. Speech accuracy for names

SpeechAnalyzer misheard a place name. It accepts context words. **Proposal:** feed in names from the outline, plus names that appear in the map as the talk goes on, and check whether that fixes the errors.

## Open questions

These need James's judgment. My suggested answer is in italics where I have one.

1. **What is an acceptable cost per hour of conversation?** *I'd aim for under $2 per hour with the map on, which looks reachable with B1 and B2.*
2. **How many cards is the right number?** One every few minutes, or one per checkable claim? *I suggest a budget of about 3 to 5 per 10 minutes, with a setting to change it.*
3. **What does "accurate" mean for us?** Catching every checkable claim, never showing a wrong card, or something in between? This decides how A5 is scored. *I'd weight a wrong card as much worse than a missed one.*
4. **What is the map for during a live talk?** Something hosts glance at, or something they read after? If it's mostly for review afterwards, live map updates can be slower and cheaper.
5. **How fine-grained should map nodes be?** One node per claim, or one per position with claims inside it?
6. **Do we need speaker labels?** The map is clearer with "who said what", but SpeechAnalyzer doesn't identify speakers. Replays could carry names, and live use would need a separate step.
7. **Is Gemini still worth keeping?** It is untested because of the quota problem. If Claude with Haiku is cheap enough, Gemini may not be needed.
8. **Which long debates should be the standard test set?** I suggest the full Shapiro vs Destiny, Chomsky vs Foucault, and one podcast that is a conversation rather than a debate.

## Suggested order of work

1. **Measurement first (A1 to A5).** About a day. Every change after this is judged by numbers.
2. **Cheap wins (B4, B5, B3).** Hide unsourced cards, re-tune proactivity, set effort per call. Small and low-risk.
3. **Incremental map plus cheaper model (B1, B2, R3).** The biggest cost and latency win. Compare model mixes on the 30-minute clip.
4. **Map structure (C1 to C4).** Active topic, collapsing, topic segments, node budget. Builds on the edit operations from step 3.
5. **UI (D1 to D4).** Canvas, columns, linking and the timeline. Best done once the map's shape has settled.
6. **Run the 60-minute clip** with everything on and report cost, delay and accuracy.

## Sources

- [Large Language Models in Argument Mining: A Survey (arXiv 2506.16383)](https://arxiv.org/html/2506.16383v1)
- [End-to-end LLM argument graphs (arXiv 2605.13793)](https://arxiv.org/html/2605.13793)
- [BCause, EMNLP 2025 demo](https://aclanthology.org/2025.emnlp-demos.61.pdf)
- [Transcripts to argument maps with human curation, DELITE 2024](https://aclanthology.org/2024.delite-1.6.pdf)
- [Real-time argument mining on social media (Springer 2024)](https://link.springer.com/chapter/10.1007/978-3-031-63536-6_7)
- [Stakeholder Suite (arXiv 2512.17347)](https://arxiv.org/html/2512.17347v1)
- [van den Braak et al., readability of argument maps, CMNA 2008](https://webspace.science.uu.nl/~prakk101/pubs/CMNA08Color.pdf)
- [Khartabil, Wells and Kennedy, large argument maps, EuroVis 2016 poster](https://diglib.eg.org/bitstream/handle/10.2312/eurp20161143/065-067.pdf)
- [Khartabil thesis, Edinburgh Napier](https://napier-repository.worktribe.com/OutputFile/390142)
- [A Scalable Method for Readable Tree Layouts (arXiv 2305.09925)](https://arxiv.org/pdf/2305.09925)
- [Kialo (Wikipedia)](https://en.wikipedia.org/wiki/Kialo)
- [Kialo Edu: advantages](https://www.kialo-edu.com/advantages)
- Claude model prices: Anthropic API pricing as of November 2026
