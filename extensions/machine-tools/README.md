# Machine Tools

The machine's editor-extension setup packages and installs Machine Tools
locally in Cursor and VS Code. It adds only `machine-local.machine-tools` to
each editor's proposed API allowlist in `argv.json`, preserving other entries.
Fully restart a running editor after the first install to load that setting.

- **Control-H / Control-L** move to the beginning/end of the line. From
  that edge, they cross to the end of the previous/start of the next line.
  In Vim Normal mode, **Control-L** uses the last character as the line end.
- **Control-Return** splits the line at the caret, or after the last
  character when the caret is on it. It stays in Vim Normal mode.
- **Machine Tools: Inspect Git Hunk** only reports the hunk at the caret.
- **Control-Command-E** opens the working file against the Git index, even
  from a staged diff. In the working-tree diff it switches the layout.
- **Machine Tools: Revert Git Hunk** replaces only the hunk at the caret
  with its staged text. The editor edit is undoable and never saved by the
  extension. The machine keymap binds it to Control-Command-R.

Use a regular working file or the modified side of an unstaged Git diff, with
one caret, no selection, and Auto Save off for Revert. Unsaved edits are
supported once the diff has caught up. Control-Command-J/K navigate unstaged
changes in a regular file or changes in an open diff, stopping at the last or
first hunk. Control-Command-A stages the hunk at the caret. For a deletion-only
hunk, Stage accepts the line just below the red block; for Revert use the
start of that line. Both also accept the end of the preceding line. At end of
file, use the position after the last character on the surviving line. Use the
gutter arrow for ambiguous mappings, unsupported boundaries, mixed line endings,
or stale diff data. Only the Stage shortcut writes to the Git index; nothing
unstages or commits.

## Check for unsaved changes before editing

With updated Machine Tools running in your editor windows, run this from the
machine repo:

```sh
node extensions/machine-tools/buffer-status.js /absolute/path/to/file
```

The check returns `dirty` (exit 1), `clean` (exit 0), or `unknown` (exit 2).
A file must be open and clean in at least one responding editor, and no
registered editor can report it dirty or fail to answer, to return `clean`.
No editor, a closed file, and a missing response are all `unknown`.
On `dirty` or `unknown`, do not edit the disk file until the relevant editor
has been checked or the user has saved it. Recheck immediately before writing;
this is a snapshot, not a lock. Reload all open editor windows after installing
an update so their buffers are included. The local check returns status only.
It never reads buffer text, opens a file in the editor, or saves anything.

## Scratch test

From the machine repo, run:

```sh
bash extensions/machine-tools/test-cursor.sh
```

The launcher uses your existing Cursor profile and sign-in, but opens a new
Extension Development window on a disposable Git repository.

1. In that Cursor window, open Source Control. Under **Changes**,
   not **Staged Changes**, open the diff for `sample.txt`.
2. Put the caret on green line 5 or 55 without selecting text. Run
   **Machine Tools: Inspect Git Hunk** from the Command Palette.
3. Expect the matching line number and “Nothing changed.” On an unchanged
   line or in a staged diff, expect a refusal. If Cursor reports missing
   diff data, the proposed API is not available in that context.

After the probe succeeds, run **Machine Tools: Revert Git Hunk** on green line
5. It should change only line 5 in the editor, leave line 30 staged and line 55
unchanged, and be reversible with one Undo. It does not save the file. Close
the scratch window and remove the temporary directory printed by the launcher.
