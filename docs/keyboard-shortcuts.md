# Keyboard shortcuts

The central reference for keyboard shortcuts I want to remember across all apps
and macOS, including built-in commands, custom bindings, and Vim sequences.
The bindings themselves live in their respective configuration files. Cursor
sections include VSCodeVim commands alongside editor shortcuts.

### Study

Shortcuts I’m practicing, across apps. Move them into their regular sections
when I’m ready.

**Sources:**

- Built-in Vim motions in Cursor (Normal mode)
- [Editor settings](../home/.dotfiles/vscode-family/settings.json) for cross-line `f` and the word-search aliases
- [Editor keybindings](../home/.dotfiles/vscode-family/keybindings.json) for `⌃ ↩` and the `⌃ D` debugger override
- [Machine Tools extension](../extensions/machine-tools/README.md) for inserting a newline
- [Karabiner](../home/.dotfiles/karabiner/karabiner.json) for the shared terminal shortcut
- [Omi Bench](../omi-bench/Mac/MacWorkspace.swift) for library search
- [Claude Desktop preferences](../config/app-preferences.json) for Quick Entry
- [macOS shortcuts](../modules/defaults/activation.nix) for the disabled Finder search shortcut

#### Claude Desktop

```text
⌘ ⌥ Space
   Open Claude Quick Entry. The macOS Finder search shortcut is disabled.
```

#### Omi Bench

```text
⌘ K
   Open and focus search in the Mac library.
```

#### Tabs

```text
⌘ H/L
   Focus the previous/next open editor tab in Cursor, with wraparound.
```

#### Terminal

```text
⌃ '
   Toggle the terminal in Cursor, Claude Desktop's Code tab, and ChatGPT/Codex Work. (⌃ `)

⌃ Shift '
   Open and focus the Cursor terminal without closing it if it’s already open.
```

#### Character jumps

```text
f {character}
   Jump to the next occurrence of the character, even on a later line.

t {character}
   Jump to just before the next occurrence on this line.

;
,
   Repeat the last f or t jump in the same/opposite direction.
```

#### Search

```text
/ {text} <enter>
? {text} <enter>
   Search forward/backward across lines. For example, /( finds the next opening parenthesis.

*/#
   Jump to the next/previous whole-word match for the word under the cursor.

Shift G
   Jump to the next whole-word match with exact case.

Shift F
   Jump to the previous whole-word match using Vim’s usual case rules.

n
Shift N
   Repeat the last text or word search in the same/opposite direction.
```

#### Scrolling

```text
⌃ F/B
   Move forward/back one screen.

⌃ D/U
   Vim: move down/up half a screen. Cursor overrides ⌃ D to start debugging.
```

#### Editing

```text
⌃ ↩
   Insert a newline at the cursor, or after it on the last character. Stay in Vim Normal mode.
```

### Cursor - Movement

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [editor settings](../home/.dotfiles/vscode-family/settings.json)
- [Machine Tools extension](../extensions/machine-tools/README.md)
- Built-in Cursor/Vim commands

The editor keybindings assign `⌃ H/J/K/L` to movement. VSCodeVim also
registers those keys by default; its handling is controlled in editor settings.

```text
h/j/k/l
←/↓/↑/→
   Move left/down/up/right in Normal mode or move the selection endpoint in Visual mode. Vertical movement follows screen lines.

⌃ H/L
   Jump to the start/end of the line. From that edge, cross to the previous line’s end/next line’s start.
   In Vim Normal mode, ⌃ L stops on the last character before crossing.

⌃ J/K
   Jump to the next/previous blank line. (⌃ ↓/↑)

⌘ J/K
   Jump to the bottom/top of the file when the editor text has focus.

⌥ ←/→
   Move left/right by whole word.

⌃ ⌘ H/L
   Move left/right by word part. (⌃ ←/→)

⌃ ⌘ ↓/↑
   Next/previous blank line outside diffs.

w/b
   Move to the next/previous word start. (3 w moves three words forward.)

0
$
   Go to the start/end of the line. Use ^ for the first nonblank character.

gg
   Go to the first line. Use : $ <enter> for the last line; Shift G is remapped.

: 42 <enter>
   Jump to line 42
```

### Cursor - Selection

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [editor settings](../home/.dotfiles/vscode-family/settings.json)
- Built-in Cursor/Vim commands

```text
Shift H/J/K/L
Shift ←/↓/↑/→
   Start or extend a selection left/down/up/right. Vertical movement follows screen lines.

⌃ Shift H/L
   Select left/right by whole word. (⌥ Shift ←/→)

⌃ ⌘ Shift H/L
   Select left/right by word part. (⌃ Shift ←/→)

v
Shift V
⌃ V
   Select characters, lines, or a rectangular block.

<esc>
   Leave Visual mode and return to Normal mode.

⌘ Shift J/K
   Add a cursor below/above outside Search. (⌥ Shift ↓/↑)
   ⌘ Shift K replaces Delete Line in the editor. In Vim Normal mode, use dd.
```

### Cursor - Editing

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [editor settings](../home/.dotfiles/vscode-family/settings.json)
- Built-in Cursor/Vim commands

```text
i
a
   Enter Insert mode before/after the cursor.

<esc>
jj
kk
   Leave Insert mode. Press repeated letters quickly.

o
Shift O
   Open a line below/above and enter Insert mode

o
   Open a new line in Markdown or MDX (Vim Normal mode)

⌥ ↓/↑
   Move the current line down/up.

⌃ Shift J/K
   Copy the current line down/up. (⌃ Shift ↓/↑)

⌫
   Delete an existing editor selection in Vim Normal mode.

dd
yy
   Delete/yank a line.

p
Shift P
   Put after/before the cursor (below/above for whole lines).

ciw
diw
yiw
   Change, delete, or yank the word under the cursor.

3 <<
3 >>
   Deindent/indent three lines, starting at the cursor

u
⌃ R
   Undo/redo in Normal mode

.
   Repeat the last edit.
```

### Cursor - Search

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [editor settings](../home/.dotfiles/vscode-family/settings.json)
- Built-in Cursor/Vim commands

```text
⌘ F
   Find in the current file.

⌘ Shift F
   Find in files across the workspace.

⌘ ⌥ J/K
   Next/previous search result. (⌘ ⌥ ↓/↑) (⌘ Shift J/K and ⌥ Shift ↓/↑ in Search)
```

### Cursor - File and Code Navigation

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- Built-in Cursor commands

```text
⌘ P
   Quick Open: find a file by name.

⌘ 1–9
   Open editor tab 1–9.

⌘ ;
   Go to definition when the editor has a definition provider.

⌃ ⌘ W
   Close the focused file and discard unsaved edits
```

### Cursor - Viewing

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- Built-in Cursor commands

```text
⌘ Shift M
   Open Markdown preview beside the source. With the preview focused, close it.

⌘ 0
   Reset zoom.
```

### Cursor - Panels and Sidebar

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)

```text
⌃ Shift N/P
   Next/previous panel (focus the panel for ⌃ Shift P)

⌘ ⌥ S
   Toggle Cursor's unified sidebar when enabled.

⌘ Shift J
   Close the panel when this key isn’t adding a cursor or navigating Search.
```

### Cursor - Git and Diffs

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [Machine Tools extension](../extensions/machine-tools/README.md)
- Built-in Cursor commands

```text
⌃ ⌘ A
   Stage the Git hunk under the cursor in a regular file or unstaged diff.
   For a deletion-only hunk, use the line immediately below it.

⌃ ⌘ R
   Revert one unstaged Git hunk in the editor, including unsaved changes, without saving. For a deletion, use the start of the line just below the red block or the end of the preceding line.
   Works in a regular file or unstaged diff. Requires a current diff, one caret, and Auto Save off.

⌃ ⌘ Shift A
   Stage the whole file and advance the list selection.

⌃ ⌘ J/K
   Next/previous unstaged change in a regular file, or next/previous change in a diff.
   Stops at the last/first change. In a diff, also ⌃ ⌘ ↓/↑.

⌥ F5
⌥ Shift F5
   Cursor’s built-in next/previous diff change, which wraps.

⌃ ⌘ E
   Open the editable working-tree diff against the Git index, inline by default.
   In that diff, switch between inline and side-by-side layouts.

⌃ C
   Toggle GitLens file-change annotations.
```

### Cursor - AI and Suggestions

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- Built-in Cursor commands

```text
⌘ K (DISABLED)
   Cursor's redirect to Agent Chat is disabled. With editor text focused, Command-K jumps to the top instead.

⌘ ↩
   Accept a Cursor suggestion or Continue jump

⌘ N, ⌘ N
   Start an agent from the empty agent workspace
```

### Cursor - Build and Test

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)

```text
⌘ Shift B
   Build, then restart the extension host

⌘ Shift H
   Restart the extension host.

⌘ Shift T
   Run the test task instead of reopening a closed editor.
```

### Cursor - Debugging

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- Built-in Cursor commands

```text
⌃ D
   Start debugging.

⌘ \
⌘ Shift \
   Continue/stop debugging.

⌘ ;
⌘ Shift ;
   Step into/out while debugging. (⌘ ; also goes to definition in the editor.)

⌘ '
   Step over while debugging

⌃ ⌘ Shift D
   Open Run and Debug when the view is enabled.
```

### Cursor - Problems

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)

```text
⌘ ]
⌃ ⌘ ]
   Next/previous problem in the current file

⌘ [
⌃ ⌘ [
   Next/previous problem across files

⌘ ⌥ Shift M
   Toggle Problems when its view is active.

⌥ F8 (DISABLED)
   Next problem in the current file.
```

### Cursor - Vim Macros

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- [editor settings](../home/.dotfiles/vscode-family/settings.json)
- Built-in Cursor/Vim commands

```text
qq … q
   Record a macro in register q; Shift Q or @q replays it.

Shift Q
   Replay macro q. (@q)
```

### Cursor - Misc

**Sources:**

- [editor keybindings](../home/.dotfiles/vscode-family/keybindings.json)
- Built-in Cursor commands

```text
⌘ Shift P
   Open the Command Palette.

⌘ J
   Focus the editor from the terminal, or focus the terminal from outside the editor text.

⌃ 1–9
   Focus editor group 1–9.
```

### macOS - Misc

**Sources:**

- Built-in macOS shortcuts
- Disables in [macOS defaults](../modules/defaults/activation.nix)
- [Karabiner-Elements config](../home/.dotfiles/karabiner/karabiner.json)

```text
⌘ Tab
   Switch apps.

⌘ `
   Cycle windows in the current app.

⌘ Shift 4
   Select an area to capture.

⌘ Shift 5
   Open screenshot and screen-recording controls.

⌘ Space
   Open Spotlight.

⌘ H (DISABLED)
   Hide the active app. Blocked outside Cursor, where it selects the previous tab.

⌃ ↓/↑ (DISABLED)
   App Exposé / Mission Control. Cursor can use these keys.
```

### AeroSpace - Window Focus and Movement

**Sources:**

- [AeroSpace config](../home/.dotfiles/aerospace.toml)

```text
⌥ H/J/K/L
   Focus the window left/below/above/right in AeroSpace.

⌥ Shift H/J/K/L
   Move the window left/down/up/right in AeroSpace.
```

### AeroSpace - Workspaces

**Sources:**

- [AeroSpace config](../home/.dotfiles/aerospace.toml)

```text
⌥ 1–5
   Switch paired workspaces on Retina and Dell.

⌥ Shift 1–5
   Move the window to the numbered workspace and follow it.

⌃ ⌥ Shift 1–5
   Move the window to the numbered workspace without following.

⌥ Tab
   Switch back to the previous AeroSpace workspace.

⌥ Shift Tab
   Move this window to the previous workspace and follow it.

⌥ I/U
   Next/previous workspace on this monitor.
```

### AeroSpace - Misc

**Sources:**

- [AeroSpace config](../home/.dotfiles/aerospace.toml)

```text
⌥ Y/O
   Next/previous monitor.

⌥ ↩
   Open a new window in the existing iTerm app.
```

### iTerm - Panes

**Sources:**

- Built-in iTerm shortcuts

```text
⌘ D
⌘ Shift D
   Split the current pane side by side / top and bottom.

⌘ ⌥ ←/↓/↑/→
   Focus a neighboring pane.

⌘ ]/[
   Cycle panes in order of use.
```

### Codex - Misc

**Sources:**

- [Codex keybindings](../home/.dotfiles/codex/keybindings.json)

```text
⌥ Space
   Open the avatar overlay.

⌘ ↩
   Queue a message.
```

### Claude Desktop - Misc

**Sources:**

- Built-in Claude Desktop shortcuts
- Any overrides live in the app’s own settings

```text
⌘ J
⌃ `
   Toggle the terminal pane in the Code tab.

⌘ /
   Open the keyboard shortcuts reference when available.
```
