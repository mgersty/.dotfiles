---
name: commit-messages
description: Write atomic commits and clear commit messages from staged diffs. Use when committing changes, drafting a commit message, or reviewing git history.
---

# Goal
Have an interactive session with the developer to determine which groups of files need to be staged and committed

# Instructions
Ask the developer which files they would like to commit and provide a nice commit message, see below.  Ask the developer if they would like to make more commits, then repeat

## Commit Messages

## Workflow
1. Inspect what is actually changing (`git status --short`, `git diff --staged`, or `git diff HEAD`).
2. Split unrelated concerns (e.g., a bug fix, refactor, or dependency bump) into separate commits.
3. Draft the message after staging so it matches the exact hunks being committed.

### Format
```text
<type>(<optional scope>): <short imperative summary>

<optional body: why, tradeoffs, or regression context>

<optional trailers: Refs / Closes / Fixes>
```

### Rules
- **Subject**: Keep it around 50–60 chars (hard cap ~72), imperative mood ("add", "fix", "extract"), lowercase after the colon, no trailing period.
- **Types**: `feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `chore`, `build`, `ci`, `style`, `revert`.
- **Body**: Leave a blank line after the subject; wrap around 72 chars and explain *why* and any edge cases—the diff already shows *what*.
- **Trailers**: Use `BREAKING CHANGE:` or `!` on the type/scope for breaking APIs, plus issue/ticket or regression references when helpful.

