# /// script
# requires-python = ">=3.12"
# dependencies = ["rapidfuzz"]
# ///
"""Score `sotto-cli transcribe --json` output against an AMI corpus reference.

    uv run scripts/score_ami.py out.json <annotations>/words EN2002a

People talk over each other in AMI and the reference keeps every word, so the word error rate is pessimistic.
"""

import json
import re
import statistics
import sys
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path

from rapidfuzz.distance import Levenshtein

FILLERS = {"uh", "um", "mm", "hmm", "mmhmm", "uhhuh", "ah", "eh", "oh", "mhm"}


def normalize(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", text.lower())


def tokens(items):
    """(word, start, speaker), normalized, in time order, without fillers."""
    cleaned = ((normalize(w), start, speaker) for w, start, speaker in items)
    return sorted((t for t in cleaned if t[0] and t[0] not in FILLERS), key=lambda t: t[1])


def reference(folder: Path, meeting: str):
    for path in sorted(folder.glob(f"{meeting}.*.words.xml")):
        for w in ET.parse(path).getroot().iter("w"):
            if w.get("punc") != "true" and w.get("starttime") and w.text:
                yield w.text, float(w.get("starttime")), path.name.split(".")[1]


def main() -> None:
    output, folder, meeting = sys.argv[1:4]
    segments = json.loads(Path(output).read_text())
    hyp = tokens((w["text"], w["start"], s.get("speaker")) for s in segments for w in s["words"])
    ref = tokens(reference(Path(folder), meeting))
    if not ref:
        sys.exit(f"no reference words for {meeting} in {folder}")

    ops = Levenshtein.opcodes([t[0] for t in ref], [t[0] for t in hyp])
    counts, pairs = Counter(), []
    for op in ops:
        n = max(op.src_end - op.src_start, op.dest_end - op.dest_start)
        counts[op.tag] += n
        if op.tag == "equal":
            pairs += zip(ref[op.src_start : op.src_end], hyp[op.dest_start : op.dest_end])
    errors = counts["replace"] + counts["insert"] + counts["delete"]
    print(f"words: {len(ref)} reference, {len(hyp)} transcribed")
    print(f"WER: {errors / len(ref):.1%} (sub {counts['replace']}, ins {counts['insert']}, del {counts['delete']})")

    offsets = [h[1] - r[1] for r, h in pairs]
    close = sum(abs(o) <= 0.5 for o in offsets) / len(offsets)
    print(f"word start: median offset {statistics.median(offsets):+.2f}s, {close:.1%} within 0.5s")

    by_speaker = defaultdict(Counter)
    for r, h in pairs:
        by_speaker[h[2]][r[2]] += 1
    # Each detected speaker counts as the person they match most often.
    correct = sum(c.most_common(1)[0][1] for c in by_speaker.values())
    print(f"speakers: {len(by_speaker)} found, {len({t[2] for t in ref})} real, {correct / len(pairs):.1%} of words right")
    for speaker, c in by_speaker.items():
        print(f"  {speaker}: {dict(c)}")


if __name__ == "__main__":
    main()
