#!/usr/bin/env python3
"""Turn a public debate transcript page into a Theseus text-replay file.

The replay format is one utterance per line. Theseus paces replay at about
150 words a minute, so 750-1500 words is roughly 5-10 minutes.

Speaker names are dropped by default, because the live app hears one shared
mic and gets no speaker labels. Long turns are split at sentence ends into
chunks of about --chunk words, the way the live recognizer splits on pauses.

Supported pages:
  * lexfridman.com transcripts (timestamped segments): use --start/--end
  * pages with "NAME:" paragraphs, e.g. chomsky.info/1971xxxx: use
    --skip-words/--words

Examples:
  python3 tools/make-replay.py https://lexfridman.com/ben-shapiro-destiny-debate-transcript \\
      --start 01:06:00 --end 01:15:00 -o samples/external/shapiro-destiny-ukraine.txt
  python3 tools/make-replay.py https://chomsky.info/1971xxxx \\
      --skip-words 0 --words 1300 -o samples/external/chomsky-foucault-opening.txt
"""
import argparse
import html
import re
import sys
import urllib.request


def fetch(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode("utf-8", errors="replace")


def clean(s: str) -> str:
    s = html.unescape(re.sub(r"<[^>]+>", " ", s))
    return re.sub(r"\s+", " ", s).strip()


def secs(ts: str) -> int:
    parts = [int(p) for p in ts.strip("() ").split(":")]
    while len(parts) < 3:
        parts.insert(0, 0)
    h, m, s = parts
    return h * 3600 + m * 60 + s


def lex_turns(page: str, start: int, end: int):
    seg = re.compile(
        r'<span class="ts-name">(.*?)</span>.*?<span class="ts-timestamp">(.*?)</span>'
        r'.*?<span class="ts-text">(.*?)</span>', re.S)
    for name, ts, text in seg.findall(page):
        t = secs(clean(ts))
        if start <= t < end:
            yield clean(name), clean(text)


def labelled_turns(page: str):
    speaker = None
    for p in re.findall(r"<p[^>]*>(.*?)</p>", page, re.S):
        raw = html.unescape(re.sub(r"<[^>]+>", "", p)).strip()
        m = re.match(r"^([A-Z][A-Z .'-]{1,30}):\s*(.*)$", raw, re.S)
        if m:
            speaker, raw = m.group(1).title(), m.group(2)
        text = re.sub(r"\s+", " ", raw).strip()
        if text and speaker:
            yield speaker, text


def chunks(text: str, size: int):
    sentences = []
    for s in re.split(r"(?<=[.!?])\s+", text):
        words = s.split()
        # Run-on sentences: cut every ~size words so no utterance runs on forever.
        while len(words) > size * 2:
            sentences.append(" ".join(words[:size]))
            words = words[size:]
        sentences.append(" ".join(words))
    buf = []
    for s in sentences:
        buf.append(s)
        if sum(len(x.split()) for x in buf) >= size:
            yield " ".join(buf)
            buf = []
    if buf:
        yield " ".join(buf)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("url")
    ap.add_argument("-o", "--out", required=True)
    ap.add_argument("--start", default="0:00", help="lexfridman.com: start time, HH:MM:SS or MM:SS")
    ap.add_argument("--end", default="99:00:00", help="lexfridman.com: end time")
    ap.add_argument("--skip-words", type=int, default=0, help="labelled pages: words to skip from the start")
    ap.add_argument("--words", type=int, default=1200, help="labelled pages: words to keep")
    ap.add_argument("--chunk", type=int, default=35, help="split long turns into ~N-word utterances")
    ap.add_argument("--speakers", action="store_true", help="keep 'Name: ' prefixes")
    a = ap.parse_args()

    page = fetch(a.url)
    if 'class="ts-segment"' in page:
        turns = list(lex_turns(page, secs(a.start), secs(a.end)))
    else:
        turns, seen = [], 0
        for name, text in labelled_turns(page):
            n = len(text.split())
            if seen + n <= a.skip_words:
                seen += n
                continue
            turns.append((name, text))
            seen += n
            if seen - a.skip_words >= a.words:
                break
    if not turns:
        sys.exit("No transcript turns found. Check the URL and the range.")

    lines = []
    for name, text in turns:
        for c in chunks(text, a.chunk):
            lines.append(f"{name}: {c}" if a.speakers else c)
    with open(a.out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    words = sum(len(l.split()) for l in lines)
    print(f"Wrote {len(lines)} lines, {words} words (~{words / 150:.1f} min at 1x) to {a.out}")


if __name__ == "__main__":
    main()
