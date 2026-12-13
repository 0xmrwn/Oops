"""Language-neutral word alignment, not an English grammatical parser."""

import difflib
import re
import unicodedata

VERSION = "words-v1"
LINE_BREAK = re.compile(r"(\r\n|\r|\n)")
# Keep combining diacritics with the word so even a final accent retains its base letter.
TOKEN = re.compile(r"\s+|\w[\w\u0300-\u036f]*|[^\w\s]", re.UNICODE)


def _changes(a, b):
    # Anchor unchanged ends so a fix stays at the right occurrence of a repeated phrase.
    start, left, right = 0, len(a), len(b)
    while start < min(left, right) and a[start] == b[start]:
        start += 1
    while left > start and right > start and a[left - 1] == b[right - 1]:
        left -= 1
        right -= 1
    matcher = difflib.SequenceMatcher(None, a[start:left], b[start:right], autojunk=False)
    for tag, i, j, k, m in matcher.get_opcodes():
        if tag != "equal":
            yield start + i, start + j, start + k, start + m


def _aligned(source, target, offset=0):
    a, b = list(TOKEN.finditer(source)), TOKEN.findall(target)
    for i, j, k, m in _changes([x.group() for x in a], b):
        start = a[i].start() if i < len(a) else len(source)
        end = a[j - 1].end() if j > i else start
        yield offset + start, offset + end, "".join(b[k:m])


def _cost(before, spans):
    return sum(len(TOKEN.findall(before[start:end])) + len(TOKEN.findall(text)) for start, end, text in spans)


def _spans(before, after):
    # Align line by line so repeated text stays on its own line. A moved break would vanish that way,
    # so keep the whole-text alignment when it changes a break and aligning by line saves no tokens.
    whole = list(_aligned(before, after))
    left, right = LINE_BREAK.split(before), LINE_BREAK.split(after)
    if left[1::2] != right[1::2]:
        return whole
    offset, by_line = 0, []
    for source, target in zip(left, right):
        if source != target:
            by_line.extend(_aligned(source, target, offset))
        offset += len(source)
    moves_break = any(LINE_BREAK.findall(before[start:end]) != LINE_BREAK.findall(text) for start, end, text in whole)
    return whole if moves_break and _cost(before, by_line) >= _cost(before, whole) else by_line


def edits(before, after, prefix="e"):
    result = []
    for start, end, replacement in _spans(before, after):
        if result and before[result[-1]["end"] : start] in {" ", "\t"}:
            old = result[-1]
            old["after"] += before[old["end"] : start] + replacement
            old["end"] = end
            old["before"] = before[old["start"] : end]
        else:
            result.append(
                {
                    "id": f"{prefix}{len(result)}",
                    "start": start,
                    "end": end,
                    "before": before[start:end],
                    "after": replacement,
                }
            )
    return result


def signature(edit):
    return edit["start"], edit["end"], edit["after"]


def optional_capital_accent(edit, language):
    if language not in {"fr", "mixed"}:
        return False
    before = unicodedata.normalize("NFC", edit["before"])
    after = unicodedata.normalize("NFC", edit["after"])

    def strip(s):
        return "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c))

    return (
        before != after
        and strip(before) == strip(after)
        and len(before) == len(after)
        and all(
            a == b or (a.isupper() and b.isupper() and strip(a) == a and strip(b) == a) for a, b in zip(before, after)
        )
    )
