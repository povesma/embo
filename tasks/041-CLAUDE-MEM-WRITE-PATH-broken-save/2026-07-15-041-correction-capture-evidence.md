# 041 correction capture - Claim Evidence

**PRD**: [041-correction-capture-prd.md](2026-07-15-041-correction-capture-prd.md),
section "Extension (planned, not started)".

| ID | Claim | Check | Date | Result |
|---|---|---|---|---|
| C-1 | 15 user prompts complained about the clear-options rule; 2 corrections were saved for them | claude-mem prompt search for the rule name (limit 60), counted; saved corrections filtered by option/choice wording | 2026-11-24 | holds; lower bound (prompts worded without the rule name are missed) |
| C-2 | Both saved corrections say the behaviour that caused the complaint is not visible | read each correction's narrative | 2026-11-24 | holds |
| C-3 | The records around a complaint hold no assistant reply text | claude-mem timeline around each correction | 2026-11-24 | holds for these two |
| C-4 | A `[correction]` line followed 6 of the 15 complaints | session transcripts: the assistant turn after each complaint | 2026-11-24 | holds for 13 found in transcripts; 2 not found |

Complaints were spread over seven days between September and November,
with up to 5 on one day.
