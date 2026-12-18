# Keyboard shortcuts

The central reference for keyboard shortcuts I want to remember across all apps
and macOS, including built-in commands, custom bindings, and Vim sequences.
The bindings themselves live in their respective configuration files. Cursor
sections include VSCodeVim commands alongside editor shortcuts.

### Cursor - Movement

```text
h/l
   Move left/right in Normal mode; move the selection endpoint in Visual mode. (←/→)

j/k
   Move down/up by screen line in Normal mode; move the selection endpoint in Visual mode. (↓/↑)

⌃ H/L
   Move left/right by whole word. (⌥ ←/→)

⌃ ⌘ H/L
   Move left/right by word part. (⌃ ←/→)

⌃ ⌘ J/K
   Next/previous blank line outside diffs. (⌃ ⌘ ↓/↑) (⌃ ↓/↑)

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

```text
Shift J/K
   Start or extend a selection down/up by screen line. (Shift ↓/↑)

Shift H/L
   Start or extend a selection left/right. (Shift ←/→)

⌃ Shift H/L
   Select left/right by whole word. (⌥ Shift ←/→)

⌃ ⌘ Shift H/L
   Select left/right by word part. (⌃ Shift ←/→)

v
Shift V
⌃ V
   Select characters, lines, or a rectangular block.

⌘ Shift J/K
   Add a cursor below/above outside Search. (⌥ Shift ↓/↑)
   ⌘ Shift K replaces Delete Line in the editor. In Vim Normal mode, use dd.
```

### Cursor - Editing

```text
i
a
   Enter Insert mode before/after the cursor.

<esc>
   Return to Normal mode. (jj from Insert mode.)

jj
   Leave Insert mode

o
Shift O
   Open a line below/above and enter Insert mode

o
   Open a new line in Markdown or MDX (Vim Normal mode)

⌃ J/K
   Move the current line down/up. (⌥ ↓/↑)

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

```text
⌘ F
   Find in the current file.

⌘ Shift F
   Find in files across the workspace.

⌘ ⌥ J/K
   Next/previous search result. (⌘ ⌥ ↓/↑) (⌘ Shift J/K and ⌥ Shift ↓/↑ in Search)

/ {text} <enter>
? {text} <enter>
   Search forward/backward for text. Use n or Shift N to repeat or reverse.

Shift G/F
   Next/previous whole-word match under the cursor. (*/#)

f {character}
   Find a character forward on this line. Repeat with ; or reverse with ,.
```

### Cursor - File and Code Navigation

```text
⌘ P
   Quick Open: find a file by name.

⌘ 1–9
   Open editor tab 1–9.

⌘ ;
   Go to definition when the editor has a definition provider.

⌘ ⌃ W
   Close the focused file and discard unsaved edits
```

### Cursor - Viewing

```text
⌘ Shift M
   Open Markdown preview beside the source. With the preview focused, close it.

⌘ 0
   Reset zoom.
```

### Cursor - Panels and Sidebar

```text
⌃ Shift N/P
   Next/previous panel (focus the panel for ⌃ Shift P)

⌘ ⌥ S
   Toggle Cursor's unified sidebar when enabled.

⌘ Shift J
   Close the panel when this key isn’t adding a cursor or navigating Search.
```

### Cursor - Git and Diffs

```text
⌃ Shift A
   Stage the whole file and advance the list selection

⌃ ⌥ Shift A
   Stage the Git hunk under the cursor in an unstaged inline or side-by-side diff.

⌃ ⌘ J/K
   Next/previous change in a diff. (⌃ ⌘ ↓/↑)
   (⌥ F5)
   (⌥ Shift F5)

⌥ E
   Toggle inline/side-by-side Git diff

⌃ C
   Toggle GitLens file-change annotations.
```

### Cursor - AI and Suggestions

```text
⌘ K
   Open Inline Edit at the cursor or selection.

⌘ ↩
   Accept a Cursor suggestion or Continue jump

⌥ D
   Toggle Cursor's AI inline diffs.

⌥ Y/N
   Accept/reject the current Cursor AI edit

⌘ N, ⌘ N
   Start an agent from the empty agent workspace
```

### Cursor - Build and Test

```text
⌘ Shift B
   Build, then restart the extension host

⌘ Shift H
   Restart the extension host.

⌘ Shift T
   Run the test task instead of reopening a closed editor.
```

### Cursor - Debugging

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

⌘ ⌃ Shift D
   Open Run and Debug when the view is enabled.
```

### Cursor - Problems

```text
⌘ ]
⌃ ⌘ ]
   Next/previous problem in the current file

⌘ [
⌃ ⌘ [
   Next/previous problem across files

⌘ ⌥ Shift M
   Toggle Problems when its view is active.

⌥ F8
   Next Problem shortcut disabled
```

### Cursor - Vim Macros

```text
qq … q
   Record a macro in register q; Shift Q or @q replays it.

Shift Q
   Replay macro q. (@q)
```

### Cursor - Misc

```text
⌘ Shift P
   Open the Command Palette.

⌘ J
   Switch between the terminal and editor

⌃ 1–9
   Focus editor group 1–9.
```

### macOS - Misc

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

⌃ ↓/↑
   App Exposé / Mission Control shortcuts disabled in macOS. Cursor can use these keys.
```

### AeroSpace - Window Focus and Movement

```text
⌥ J/K
   Focus the window below/above in AeroSpace.

⌥ H/L
   Focus the window left/right in AeroSpace.

⌥ Shift H/L or J/K
   Move the window left/right or down/up in AeroSpace.
```

### AeroSpace - Workspaces

```text
⌥ 1–5
   Switch paired workspaces on Retina and Dell.

⌥ Shift 1–5
   Move the window to the numbered workspace and follow it.

⌥ ⌃ Shift 1–5
   Move the window to the numbered workspace without following.

⌥ Tab
   Switch back to the previous AeroSpace workspace.

⌥ Shift Tab
   Move this window to the previous workspace and follow it.

⌥ I/U
   Next/previous workspace on this monitor.
```

### AeroSpace - Misc

```text
⌥ Y/O
   Next/previous monitor.

⌥ ↩
   Open a new window in the existing iTerm app.
```

### iTerm - Panes

```text
⌘ D
⌘ Shift D
   Split the current pane side by side / top and bottom.

⌘ ⌥ ←/→/↓/↑
   Focus a neighboring pane.

⌘ ]/[
   Cycle panes in order of use.
```

### Codex - Misc

```text
⌥ Space
   Open the avatar overlay.

⌘ ↩
   Queue a message.
```
