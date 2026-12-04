# Incremental Fix

When a person checks a long prompt in several passes, each follow-up Fix sends the sentences they are still writing. If the last checked draft ended mid-sentence, that sentence goes with the new text. A person can select a passage explicitly to check it again.

## Recognizing an append

Fix keeps one checkpoint in memory for five minutes after a successful whole-field correction or a clear answer. It records the checked text, the beginning of the last editable range, the provider configuration revision, the prompt version and the identity of the field. A selected passage, an opaque editor or an incomplete paste cannot establish a checkpoint.

Reuse requires the same process, Accessibility element, window, page and capture strategy. Web content also requires a known page and an unambiguous reading order. The new draft must begin with the entire checkpoint, UTF-16 unit for unit. A change to an earlier word, space or Unicode encoding makes the draft eligible for a full Fix again. Explicit selections keep their own scope.

The cut falls at a sentence or line boundary in the checked text. A period in an abbreviation or decimal can belong to a continuing sentence. The cut can advance as the person writes. A later pass keeps everything before the previous cut private. A continuation with no established boundary uses the whole draft.

## Applying a correction

The provider receives the editable text and the usual Fix instructions. The prefix stays available locally for checking protected spans such as links, code and mentions. The 16,000 UTF-16-unit request limit applies to the submitted text. A verified append can therefore be fixed after the full draft passes that limit.

The transaction retains the full captured value and actual caret. Each paste is derived from a difference inside the editable range and translated to a field offset. An intervening edit makes the incremental write fail its preflight. Copy correction then offers the reconstructed draft. Stats count the submitted words. The existing debug log records the submitted source and, when enabled, the captured draft.

Pressing Fix again on a just-corrected field restores the text as it stood immediately before that press. The next press reapplies the same correction from memory. Appending text starts a new correction.

## Windowless comparison

OopsEval replayed three presses on each of three public long-prompt fixtures using Claude Haiku 5.5 at low effort. The first call was shared. Each mode then carried its own actual output forward into the next press. The final drafts were approximately 2,100 to 5,200 characters long.

| Six follow-up requests per mode | Whole draft | Incremental |
| --- | ---: | ---: |
| Input tokens including provider overhead | 17,646 | 13,941 |
| Median provider time | 8.32 s | 6.25 s |
| Final drafts exactly matching the reference | 1 of 3 | 1 of 3 |

On the English settings prompt, incremental Fix added two optional commas. On the mixed-language migration prompt, whole-draft Fix changed a comma to a sentence break. On the French migration prompt, both modes collapsed the same double space. Five additional pairs covered typos, French agreement, language switching, an unfinished sentence and a fictional name. Each mode matched four of the five references and missed the name correction.

This small comparison supports trying incremental Fix for append-heavy prompts. Its timing covers the provider call. Press-to-paste latency and acceptance in native and WebKit editors require a foreground run.

The [eval corpus](../fixtures/eval/cases.jsonl) contains the long examples under `en-l-001`, `fr-l-003` and `fr-xl-003`.
