# 047 conclusion harness - Claim Evidence

**PRD**: [047-conclusion-harness-prd.md](2026-07-24-047-conclusion-harness-prd.md),
sections "Field evidence" and "Next step: measure turn endings".

| ID | Claim | Check | Date | Result |
|---|---|---|---|---|
| C-1 | At least 15 complaints about the closing-choice rule, no decline over time | claude-mem prompt search, counted by day (see the 041 evidence file) | 2026-11-24 | holds; lower bound |
| C-2 | In 11 violations with the reply recovered, `Decide-check:` was present in 7; in 6 it said "ask" and a prose choice followed | session transcripts: closing text, tool names and check lines of the turn before each complaint | 2026-11-24 | holds |
| C-3 | In 3 sessions, 16 turn endings offered a choice in prose; 4 drew a complaint | transcripts: turns counted by closing action | 2026-11-24 | holds; classified from a short excerpt, so approximate |
| C-4 | The dialog was used in 13 of 15 turns after a complaint | same pass as C-2 | 2026-11-24 | holds |
| C-5 | 4 of the 11 violations used the dialog earlier in the turn and ended in prose | same pass as C-2 | 2026-11-24 | holds |
| C-6 | A turn-end hook receives the final reply text and can refuse the ending | Claude Code hooks docs: Stop input `last_assistant_message`, `background_tasks`; `decision: "block"` | 2026-11-24 | holds per docs; not yet tried |
| C-7 | The status line can stay current while a session is idle | Claude Code status line docs: re-runs per message and on `refreshInterval` | 2026-11-24 | holds per docs; not yet tried |

How the 11 violations ended: question in prose 4; typed option list 4;
no options 3. The 55 turn endings in 3 sessions: 13 on a dialog, 42
without; of the 38 not complained about, 12 were prose choices, 10
waits for background work, 12 statements with no next step, 2
instructions to run something, 2 cut off by the user.
