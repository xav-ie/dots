"""Runs Dayflow's Claude timeline call so it writes only new detail lines.

Every 15 minutes Dayflow asks Claude to rewrite the connected previous cards
plus the new window, and to copy each previous card's detailedSummary lines
word for word. Those copies are most of the call's output. This proxy tells
the model to write only the lines it adds, puts the stored lines back into
the reply before Dayflow reads it, and runs the call at low effort without
prompt caching.

Usage: dayflow-timeline-proxy <claude> <Dayflow's arguments...>. The prompt
arrives on stdin, as stream-json with the frames on
the first turn and as plain text on correction turns, which resume the
session. A turn the proxy cannot rewrite runs unchanged.
"""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

STATE = Path(os.environ.get("TMPDIR", "/tmp")) / "dayflow-timeline-proxy"
KEEP_RULE = re.compile(r"^- Keep the detailedSummary lines of previous cards word for word.*$", re.MULTILINE)
NEW_RULE = (
    "- The detailedSummary lines of previous cards are stored and are put back automatically, "
    "placed by their times. For a previous card, write in detailedSummary only the lines you add "
    "(an empty string when you add none) and never repeat a stored line. Write every other field, "
    "including startTime, endTime, title and summary, in full for every card."
)
REMINDER = (
    "\n\nAs before, write in detailedSummary only the lines you add; "
    "the stored lines of previous cards are put back automatically."
)
PREVIOUS = re.compile(r"^Previous cards: (.*)$", re.MULTILINE)
CLOCK = re.compile(r"^\s*(\d{1,2}):(\d{2})\s*([AP]M)", re.IGNORECASE)


def clock_minutes(text):
    m = CLOCK.match(text or "")
    if not m:
        return None
    hour = int(m.group(1)) % 12 + (12 if m.group(3).upper() == "PM" else 0)
    return hour * 60 + int(m.group(2))


def lowered_effort(args):
    out = list(args)
    for i, arg in enumerate(out[:-1]):
        if arg == "--effort":
            out[i + 1] = "low"
        elif arg == "--settings":
            try:
                settings = json.loads(out[i + 1])
                settings["effortLevel"] = "low"
                out[i + 1] = json.dumps(settings)
            except ValueError:
                pass
    return out


def flag_value(args, flag):
    for i, arg in enumerate(args[:-1]):
        if arg == flag:
            return args[i + 1]
    return None


def rewrite_first_turn(stdin):
    """Returns the rewritten stream-json message and the previous cards."""
    message = json.loads(stdin)
    content = message["message"]["content"]
    prompt = content[0]["text"]
    found = PREVIOUS.search(prompt)
    if not found or not KEEP_RULE.search(prompt):
        return None, None
    previous = json.loads(found.group(1))
    if not previous:
        return None, None
    # Dayflow's encoder escapes every slash, which the model then copies.
    shown = "Previous cards: " + json.dumps(previous, ensure_ascii=False)
    prompt = prompt[: found.start()] + shown + prompt[found.end():]
    content[0]["text"] = KEEP_RULE.sub(lambda _: NEW_RULE, prompt, count=1)
    return json.dumps(message, ensure_ascii=False) + "\n", previous


def stitch(answer, previous):
    """Puts the previous cards' stored lines back into the model's cards."""
    start, end = answer.find("["), answer.rfind("]")
    cards = json.loads(answer[start:end + 1])
    anchor = min(m for m in (clock_minutes(c.get("startTime")) for c in previous) if m is not None)

    def minute(text):
        m = clock_minutes(text)
        if m is not None and m < anchor - 6 * 60:
            m += 24 * 60
        return m

    spans = [(minute(c.get("startTime")), minute(c.get("endTime"))) for c in cards]

    def home(m):
        for i, (s, e) in enumerate(spans):
            if s is not None and e is not None and s <= m < e:
                return i
        starts = [(abs(s - m), i) for i, (s, _) in enumerate(spans) if s is not None]
        return min(starts)[1]

    stored = [[] for _ in cards]
    for card in previous:
        card_start = minute(card.get("startTime"))
        for line in (card.get("detailedSummary") or "").split("\n"):
            if line.strip():
                at = minute(line)
                stored[home(at if at is not None else card_start)].append(line)
    for card, lines in zip(cards, stored, strict=True):
        taken = {minute(line) for line in lines} - {None}
        added = [
            line for line in (card.get("detailedSummary") or "").split("\n")
            if line.strip() and line not in lines and minute(line) not in taken
        ]
        card["detailedSummary"] = "\n".join(lines + added)
    return json.dumps(cards, ensure_ascii=False, indent=2)


def stitched_output(stdout, previous):
    """Swaps the result text in claude's json or stream-json output."""
    def fix(event):
        if isinstance(event, dict) and event.get("type") == "result" and event.get("result"):
            event["result"] = stitch(event["result"], previous)
            return True
        return False

    try:
        whole = json.loads(stdout)
    except ValueError:
        lines = stdout.splitlines()
        for i in range(len(lines) - 1, -1, -1):
            try:
                event = json.loads(lines[i])
            except ValueError:
                continue
            if fix(event):
                lines[i] = json.dumps(event, ensure_ascii=False)
                return "\n".join(lines) + "\n"
        raise ValueError("no result event") from None
    events = whole if isinstance(whole, list) else [whole]
    if not any(fix(e) for e in reversed(events)):
        raise ValueError("no result event") from None
    return json.dumps(whole, ensure_ascii=False) + "\n"


def log(entry):
    entry["at"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    with open(STATE / "log.jsonl", "a") as f:
        f.write(json.dumps(entry) + "\n")


def main():
    claude, dayflow_args = sys.argv[1], sys.argv[2:]
    STATE.mkdir(parents=True, exist_ok=True)
    for old in STATE.glob("*.json"):
        if time.time() - old.stat().st_mtime > 86400:
            old.unlink(missing_ok=True)

    stdin = sys.stdin.buffer.read().decode()
    run_args = lowered_effort(dayflow_args)
    previous, sent = None, stdin
    session = flag_value(dayflow_args, "--session-id")
    resumed = flag_value(dayflow_args, "--resume")
    try:
        if session:
            sent, previous = rewrite_first_turn(stdin)
            if previous is None:
                sent = stdin
            else:
                (STATE / f"{session}.json").write_text(json.dumps(previous))
        elif resumed and (STATE / f"{resumed}.json").exists():
            previous = json.loads((STATE / f"{resumed}.json").read_text())
            sent = stdin + REMINDER
    except (ValueError, KeyError, IndexError, TypeError) as error:
        previous, sent = None, stdin
        log({"session": session or resumed, "rewrite_error": repr(error)})

    # Each call's input is mostly fresh screenshots, so a cache write (billed
    # above plain input) is never read back; only the rare correction turn
    # would reuse it.
    env = {**os.environ, "DISABLE_PROMPT_CACHING": "1"}
    done = subprocess.run([claude, *run_args], input=sent.encode(), capture_output=True, check=False, env=env)
    stdout = done.stdout.decode()
    sys.stderr.write(done.stderr.decode())
    if previous is not None and done.returncode == 0:
        try:
            stdout = stitched_output(stdout, previous)
            log({"session": session or resumed, "stitched": True})
        except (ValueError, KeyError, IndexError, TypeError) as error:
            log({"session": session or resumed, "stitch_error": repr(error)})
    sys.stdout.write(stdout)
    sys.exit(done.returncode)


main()
