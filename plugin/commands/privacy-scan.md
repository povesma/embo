---
description: >
  Search the repository's existing commit history for private content
  that may already be published — never-publish paths, secret formats,
  private terms, home-folder paths — and report each finding with its
  full commit hash. Manual only; never run as part of another step.
---

# Privacy Scan of Existing History

The commit and push checks stop new private content. This command looks
for content that is **already** in history, for example from before the
privacy policy existed. Run it only when the user asks for it: it walks
every commit and can take a while on a large repository.

## Process

### Step 1: Choose the range

With no argument, every commit in the repository is scanned. When the
user names a range (for example `origin/main`, or `<old>..<new>`), pass
it through unchanged. For a repository other than the current folder
(another checkout, a worktree), put `-C <dir>` first:
`embo-privacy -C <dir> scan-history`.

### Step 2: Run the scan

```bash
embo-privacy scan-history
```

or, with a range:

```bash
embo-privacy scan-history <range>
```

It prints one line per finding — file, line, check, and the full
40-character commit hash — never the matched text, a progress line
every 200 commits, and a summary. With no policy in the repository it
still checks secret formats and home-folder paths, and says so.

### Step 3: Report

Show the findings and the summary to the user as printed. Then state
plainly:

- **The full hashes stay in this session.** Never write them into a
  committed file (a task list, a note, a commit message): a committed
  record of a leaked commit's hash re-exposes it.
- **More pushes cannot fix a leak.** A new commit that deletes the
  content leaves the old commit reachable, and rewriting history does
  not remove copies the host keeps (cached views, forks, pull-request
  refs). The way out is the host's support: on GitHub, contact GitHub
  Support (see GitHub's "Removing sensitive data from a repository"
  guide); other hosts have an equivalent support route.
- **A leaked secret is compromised.** Rotate it first, whatever happens
  to the history.

Do not start a history rewrite or push anything as part of this
command. Offer next steps through `AskUserQuestion` and act only on the
user's choice.
