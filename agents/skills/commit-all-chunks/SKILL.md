---
name: commit-all-chunks
description: Commit all current uncommitted changes in a requested scope in small, self-contained chunks.
---

# Commit All Chunks

Commit every current uncommitted change of the requested content in small self-contained chunks. If it wasn't specified what content to commit, and there are changes unrelated to the work you have done in this thread, then first ask if the developer wants all changes committed, or just the work that you have done. Make commits only; do not edit code without separate approval. If you find issues to be addressed along the way before committing, then proceed with all commits that make sense without those changes, and then stop to ask what to do about the things that ought to be fixed first.

- Do not change file contents. Ask before fixing anything discovered during commit preparation.
- Inspect staged and unstaged state and preserve the user's intended index boundaries where possible.
- Choose the smallest self-contained remaining chunk, stage only that chunk, commit it, and repeat.
- Use a concise summary message per commit, followed by one bullet per line with optional additional information, with no blank lines between bullets.
- Finish with no uncommitted changes, or report exactly what could not be committed and why.
