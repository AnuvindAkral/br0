#!/usr/bin/env python3
"""yap2brief: turn a messy voice dump into a structured AI brief.

Deterministic, stdlib only. It does not pretend to understand everything.
It extracts the parts an agent needs before acting:

  Goal, Do, Don't/exclusions, Analogy, References, Numbers/deadlines,
  Corrections (latest wins), Open questions.

The companion SKILL.md tells the agent how to resolve references against
the project/vault (grep, qmd) and when to ask its one clarifying question.
"""

from __future__ import annotations

import argparse
import json
import re
import sys

FILLER_STARTS = [
    "so basically", "basically", "actually", "so yeah", "yeah so", "and also",
    "also", "like", "right", "okay so", "ok so", "see", "look", "now",
]

INTENT_WORDS = (
    "want", "need", "build", "make", "create", "fix", "design", "find",
    "look into", "research", "run", "test", "check", "install", "update",
    "generate", "write", "connect", "keep", "open", "change", "upgrade",
)

EXCLUSION_MARKERS = (
    "don't", "dont", "do not", "never", "avoid", "without", "except",
    "not ", "no ", "don't worry", "is not", "shouldn't", "must not",
)

CORRECTION_MARKERS = (
    "forget that", "forget about", "actually no", "no wait", "instead",
    "scratch that", "not that", "rather",
)

REF_PATTERNS = [
    r"https?://[^\s\"')]+",
    r"(?:/Users/|~/|\./|src/|docs/)[^\s\"',;:]+",
    r"\b[\w\-]+(?:\.[\w\-]+)*\.(?:md|swift|py|pptx|json|ya?ml|toml|sh|txt|html|css|js|ts)\b",
    r"\"[^\"]{3,80}\"",
    r"@[\w\-]+",
    r"\b[A-Z][A-Za-z0-9\-]{2,}\b",
]

NUMBER_PATTERN = re.compile(
    r"(?:₹|Rs\.?|INR|\$)\s?\d[\d,]*(?:\.\d+)?\s?(?:k|K|m|M|cr)?"
    r"|\b\d+(?:\.\d+)?\s?(?:%|GB|TB|MB|Mbps|mbps|days?|hours?|hrs?|minutes?|mins?|tok/s|fps)\b"
    r"|\b\d{1,2}\s(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\w*\b"
    r"|\b\d{4}-\d{2}-\d{2}\b"
)

ANALOGY_PATTERN = re.compile(r"\b(?:like|as if|similar to|same as|exactly like)\b[^.!?]*", re.I)


def split_sentences(text: str) -> list[str]:
    flat = re.sub(r"\s+", " ", text).strip()
    if not flat:
        return []
    parts = re.split(r"(?<=[.!?])\s+", flat)
    return [p.strip(" -*\t") for p in parts if p.strip(" -*\t")]


def clean_start(sentence: str) -> str:
    out = sentence.strip()
    lowered = out.lower()
    for filler in FILLER_STARTS:
        if lowered.startswith(filler + " "):
            out = out[len(filler):].strip(" ,")
            lowered = out.lower()
            break
    return out[:1].upper() + out[1:] if out else out


def extract_references(sentences: list[str]) -> list[str]:
    refs: list[str] = []
    seen: set[str] = set()
    for sentence in sentences:
        for pattern in REF_PATTERNS:
            for match in re.findall(pattern, sentence):
                token = match.strip("\"'(),;:")
                if len(token) < 3 or token.lower() in seen:
                    continue
                seen.add(token.lower())
                refs.append(token)
    return refs


def parse_brief(text: str) -> dict:
    sentences = [clean_start(s) for s in split_sentences(text)]

    goal = ""
    for sentence in sentences:
        low = sentence.lower()
        if any(word in low for word in INTENT_WORDS):
            goal = sentence.rstrip(".!?")
            break
    if not goal and sentences:
        goal = sentences[0].rstrip(".!?")

    do_items, dont_items, corrections, questions = [], [], [], []
    for sentence in sentences:
        low = sentence.lower()
        if sentence.endswith("?"):
            questions.append(sentence)
        if any(marker in low for marker in CORRECTION_MARKERS):
            corrections.append(sentence)
        if any(marker in low for marker in EXCLUSION_MARKERS):
            dont_items.append(sentence)
        elif any(word in low for word in INTENT_WORDS) and sentence.rstrip(".!?") != goal:
            do_items.append(sentence)

    analogy = [m.group(0).strip() for m in ANALOGY_PATTERN.finditer(" ".join(sentences))]
    numbers = []
    for match in NUMBER_PATTERN.finditer(" ".join(sentences)):
        token = match.group(0).strip()
        if token not in numbers:
            numbers.append(token)

    return {
        "goal": goal,
        "routing": routing_for(goal, do_items, questions),
        "do": do_items,
        "dont": dont_items,
        "analogy": analogy,
        "references": extract_references(sentences),
        "numbers": numbers,
        "corrections": corrections,
        "questions": questions,
        "sentences": sentences,
    }


DOMAIN_GROUPS = {
    "research": ("find", "look into", "research", "search", "what are people", "trending"),
    "build": ("build", "create", "fix", "design", "implement", "develop", "upgrade", "code"),
    "verify": ("test", "check", "validate", "verify", "make sure", "stress"),
    "media": ("meeting", "record", "transcribe", "ppt", "slides", "email", "notes", "call"),
    "device": ("wifi", "wi-fi", "ethernet", "router", "screen", "system audio", "permission", "accessibility"),
}


def routing_for(goal: str, do_items: list[str], questions: list[str]) -> dict:
    """Decide swarm vs solo from the brief itself, conservatively."""
    text = " ".join([goal, *do_items, *questions]).lower()
    domains = [name for name, words in DOMAIN_GROUPS.items()
               if any(word in text for word in words)]
    explicit_swarm = "swarm" in text
    if "device" in domains and not explicit_swarm:
        return {
            "mode": "solo+device",
            "workers": 0,
            "lead": "main session with coordinator verification",
            "reason": "device/meeting work needs live Mac state, one driver at a time",
        }
    wants_swarm = explicit_swarm or len(domains) >= 3
    if wants_swarm:
        workers = 5 if len(domains) >= 4 else 3
        return {
            "mode": "swarm",
            "workers": workers,
            "lead": "orchestrator + department subagents, one owner per file",
            "reason": f"independent domains detected: {', '.join(domains) or 'explicit swarm request'}",
        }
    if "device" in domains or "media" in domains:
        return {
            "mode": "solo+device",
            "workers": 0,
            "lead": "main session with coordinator verification",
            "reason": "device/meeting work needs live Mac state, one driver at a time",
        }
    return {
        "mode": "solo",
        "workers": 0,
        "lead": "main session",
        "reason": "single bounded task; swarm overhead would exceed the work",
    }


def to_markdown(brief: dict) -> str:
    lines = ["# AI Brief (from yap)", ""]
    lines += ["## Goal", brief["goal"] or "(unclear — ask one question)", ""]
    sections = [
        ("Do", brief["do"]),
        ("Don't / exclusions", brief["dont"]),
        ("Analogy / target shape", brief["analogy"]),
        ("References (resolve before acting)", brief["references"]),
        ("Numbers and deadlines", brief["numbers"]),
        ("Corrections (latest wins)", brief["corrections"]),
        ("Open questions", brief["questions"]),
    ]
    for title, items in sections:
        lines += [f"## {title}"]
        if items:
            lines += [f"- {item}" for item in items]
        else:
            lines += ["- (none stated)"]
        lines.append("")
    route = brief.get("routing", {})
    lines += [
        "## Routing",
        f"- mode: {route.get('mode', 'solo')} (workers: {route.get('workers', 0)})",
        f"- lead: {route.get('lead', 'main session')}",
        f"- why: {route.get('reason', '')}",
        "",
        "## Acceptance",
        "- (agent: derive from Goal + Do; name the test that proves it)",
        "",
        "Rules carried over: latest correction wins; exclusions are hard stops;",
        "references must be resolved against files/vault before acting;",
        "ask at most one question, only if the answer changes what gets built.",
        "",
    ]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Turn a messy voice dump into a structured AI brief.")
    parser.add_argument("file", nargs="?", help="text file, or - for stdin (default stdin)")
    parser.add_argument("--json", action="store_true", help="emit JSON instead of Markdown")
    args = parser.parse_args(argv)

    if args.file and args.file != "-":
        with open(args.file, encoding="utf-8") as handle:
            text = handle.read()
    else:
        text = sys.stdin.read()

    brief = parse_brief(text)
    if args.json:
        print(json.dumps(brief, indent=2, ensure_ascii=False))
    else:
        print(to_markdown(brief))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
