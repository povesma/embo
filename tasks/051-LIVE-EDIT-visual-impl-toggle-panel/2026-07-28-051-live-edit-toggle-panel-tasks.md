# live-edit-toggle-panel - Task List

PRD and tech-design in this folder. `/embo:visual-impl` can inject a
floating panel into the live page to switch candidate changes on and
off, then write the accepted set back to source. The panel is one file,
`plugin/commands/live-edit-panel.js`, which `visual-impl.md` loads; its
spec is the file's header comment.

## Facts to keep

- Registry entry: `{ id, label, kind, apply, sourceLocator }`. `kind` is
  `style`, `markup` or `logic` and only decides how the preview is
  applied. `apply` is always the literal replacement source text, never
  a description, so lock-in needs no new judgement.
- One write-back target: the project's own source, found through
  `sourceLocator`. No per-target routing (CMS, database); this was
  rejected in the design.
- A style candidate must carry its own specificity (`!important` or a
  specific selector) when the target is already styled; check the
  computed style, since an injected rule can lose silently.
- Export is the full change set (file, selector, literal `apply` for each
  ON entry), not a list of ids.
- Lock-in halts before writing anything if any `sourceLocator` no longer
  resolves. Afterwards all injected panel, style and script code is
  removed; an abandoned session needs no cleanup.
- Surviving navigation is browser-side, so a link click and an agent
  `goto` behave the same: state in `localStorage`; `addInitScript` plus
  DOM work deferred to DOMContentLoaded (`document.head` is null at
  document start); history hooks for single-page apps; a
  MutationObserver re-attaches the panel if the app replaces `body`.
  Only the first run saves the ON set; later runs must not overwrite it.
- Test in a fresh browser session: stale `addInitScript` registrations
  from earlier runs gave false failures.
- Live-edit is mentioned only in the help text; the profile key
  `tools.visual_impl.live_edit_mention` (default `true`) hides it. No
  shipped profile turns it off.

## Done (2026-07-28 to 08-14)

- [X] 1.0 Panel with per-row and bulk toggles, drag. → live
- [X] 2.0 Live preview for style, markup and logic. → live, alone and
  combined
- [X] 3.0 Export, lock-in to a real file, cleanup. → live: file matched
  the ON set exactly
- [X] 4.0 Add candidates at any time; survives real navigation. → live,
  two navigations in a fresh session
- [X] 5.0 Help-text mention with opt-out; EXPERIMENTAL label removed from
  the command and the reviewer agent.
