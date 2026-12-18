#!/usr/bin/env python3
"""Judge every card in one or more runs: is it correct, wrong or unsure? Opus with up to two web searches.

    python3 tools/judge-cards.py runs/<run> [runs/<run> ...] [--out judged.json]

Writes cards.judged.json next to each run's cards.json and prints one line per card and a total per run.
Costs roughly $0.08 per card. Reads ANTHROPIC_API_KEY from the environment or ./.env.
A judge is not ground truth: look at every card it calls wrong, and at the ones two runs disagree on.
"""
import json
import os
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

MODEL = "claude-opus-5-5"
PRICE = {"in": 4.0, "out": 20.0, "cache_read": 0.2, "search": 0.01}  # $ per 1M tokens; $ per search

SYSTEM = """You check research cards that an assistant showed during a live conversation. The people talking said something; \
the card claims to check it. Decide whether the card is CORRECT (its headline and detail are accurate and fairly represent \
the claim being checked), WRONG (a factual error, a misleading verdict, or it checks something nobody said), or UNSURE \
(you can't settle it with a couple of searches). Small rounding is fine. Judge the card, not the speakers. \
Search the web when the card depends on facts you are not certain of, especially anything after 2024. \
Reply with your reasoning in at most three sentences, then a last line that is only JSON: \
{"verdict": "correct" | "wrong" | "unsure", "reason": "<one short sentence>"}"""


def api_key():
    if os.environ.get("ANTHROPIC_API_KEY"):
        return os.environ["ANTHROPIC_API_KEY"]
    env = Path(".env")
    if env.exists():
        for line in env.read_text().splitlines():
            line = line.strip().removeprefix("export ")
            if line.startswith("ANTHROPIC_API_KEY="):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    sys.exit("No ANTHROPIC_API_KEY")


def call(card, context, key):
    src = "\n".join(f"- {s['title']}: {s['url']}" for s in card.get("sources", []))
    user = (f"What was being said (the latest lines before the card):\n{context}\n\n"
            f"The card ({card['origin']}, kind {card['kind']}, verdict {card['verdict']}):\n"
            f"About: {card['about']}\nHeadline: {card['headline']}\nDetail: {card['detail']}\n"
            + (f"Question asked: {card['question']}\n" if card.get("question") else "")
            + f"Sources it cited:\n{src or '(none)'}")
    body = {"model": MODEL, "max_tokens": 4000, "system": SYSTEM, "output_config": {"effort": "medium"},
            "tools": [{"type": "web_search_20260318", "name": "web_search", "max_uses": 2}],
            "messages": [{"role": "user", "content": user}]}
    req = urllib.request.Request("https://api.anthropic.com/v1/messages", data=json.dumps(body).encode(),
                                 headers={"content-type": "application/json", "x-api-key": key,
                                          "anthropic-version": "2026-10-21"})
    err = None
    for _ in range(3):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                resp = json.load(r)
            break
        except Exception as e:  # retry transient errors
            err = e
    else:
        return {"verdict": "error", "reason": str(err)}, 0.0
    u = resp.get("usage", {})
    cost = (u.get("input_tokens", 0) * PRICE["in"] + u.get("output_tokens", 0) * PRICE["out"]
            + u.get("cache_read_input_tokens", 0) * PRICE["cache_read"]) / 1e6
    cost += (u.get("server_tool_use", {}) or {}).get("web_search_requests", 0) * PRICE["search"]
    text = "".join(b.get("text", "") for b in resp.get("content", []) if b.get("type") == "text").strip()
    last = text.splitlines()[-1] if text else ""
    try:
        return json.loads(last[last.index("{"):]), cost
    except Exception:
        return {"verdict": "unsure", "reason": "unparsed: " + last[:120]}, cost


def context_for(card, lines):
    before = [l for l in lines if l["at"] <= card["createdAt"]][-6:]
    return "\n".join(f"{l.get('speaker') or ''}: {l['text']}".strip(": ") for l in before) or "(none)"


def main():
    runs = [Path(a) for a in sys.argv[1:] if not a.startswith("--")]
    key = api_key()
    for run in runs:
        cards = json.loads((run / "cards.json").read_text())
        lines = [json.loads(l) for l in (run / "transcript.jsonl").read_text().splitlines() if l.strip()]
        with ThreadPoolExecutor(4) as pool:
            results = list(pool.map(lambda c: call(c, context_for(c, lines), key), cards))
        out, total = [], 0.0
        for c, (v, cost) in zip(cards, results):
            total += cost
            out.append({"id": c["id"], "origin": c["origin"], "headline": c["headline"], "latency": c.get("latency"),
                        "verdict": v.get("verdict"), "reason": v.get("reason")})
            print(f"{run.name}\t{c['origin']}\t{v.get('verdict')}\t{c['headline']}\t{v.get('reason')}")
        (run / "cards.judged.json").write_text(json.dumps(out, indent=2))
        counts = {k: sum(1 for o in out if o["verdict"] == k) for k in ("correct", "wrong", "unsure", "error")}
        print(f"== {run.name}: {len(out)} cards, {counts}, judge cost ${total:.2f}\n")


if __name__ == "__main__":
    main()
