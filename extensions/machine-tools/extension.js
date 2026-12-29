"use strict";

const { basename } = require("node:path");
const { serveBufferStatus } = require("./buffer-status");

function gitResource(uri) {
  if (uri?.scheme !== "git") return undefined;
  try {
    return JSON.parse(uri.query);
  } catch {
    return undefined;
  }
}

function findHunk(diffInformation, modifiedUri, line, column, document, expectedRef = "~", stage = false) {
  if (!Array.isArray(diffInformation) || diffInformation.length === 0) {
    return { error: "No diff data. Open the unstaged Git diff and focus its modified side." };
  }
  const matches = [];
  for (const diff of diffInformation) {
    if (
      diff.isStale !== false || diff.modified?.toString() !== modifiedUri
      || diff.original?.scheme !== "git"
    ) continue;
    let ref;
    try {
      ({ ref } = JSON.parse(diff.original.query));
    } catch {
      continue;
    }
    if (ref !== expectedRef) continue;
    for (const change of diff.changes) {
      const { startLineNumber: start, endLineNumberExclusive: end } = change.modified;
      // Match the built-in Stage Hunk caret range for deletion-only changes.
      const deletionAnchor = start === end && document && (
        (line === start && line <= document.lineCount && (stage || start === 1 || column === 0))
        || (line === start - 1 && line >= 1 && line <= document.lineCount
          && column === document.lineAt(line - 1).text.length)
      );
      if ((start <= line && line < end) || deletionAnchor) matches.push({ change, original: diff.original });
    }
  }
  if (matches.length !== 1) {
    return { error: "No unambiguous current hunk. Try a green line or the start of the line below a deletion." };
  }
  return matches[0];
}

function quickDiff(information, uri) {
  const diffs = Array.isArray(information) ? information : [];
  // The built-in Stage Hunk first selects "~", then the regular editor's
  // empty-ref index snapshot. Refuse any mismatch instead of staging from HEAD.
  if (diffs.some(d => gitResource(d.original)?.ref === "~")) return undefined;
  const candidates = diffs.filter(d => gitResource(d.original)?.ref === "");
  if (candidates.length !== 1) return undefined;
  const [diff] = candidates;
  return diff.isStale === false && diff.modified?.toString() === uri.toString()
      && gitResource(diff.original)?.path === uri.fsPath
    ? diff
    : undefined;
}

function adjacentChange(changes, line, forward, side = "modified") {
  const ordered = changes.map(change => change[side])
    .sort((a, b) => a.startLineNumber - b.startLineNumber);
  if (forward) return ordered.find(range => range.startLineNumber > line);
  return ordered.findLast(range =>
    range.startLineNumber < line
    && range.endLineNumberExclusive <= line
  );
}

function compareDiff(information, tab) {
  // Cursor publishes the editor comparison last, after any gutter diffs.
  const diff = information?.at(-1);
  return diff?.isStale === false
      && diff.original?.toString() === tab.original.toString()
      && diff.modified?.toString() === tab.modified.toString()
    ? diff
    : undefined;
}

function lineEdge(document, { line, character }, forward, onLastCharacter = false) {
  const end = n => document.lineAt(n).text.length;
  if (forward) {
    const text = document.lineAt(line).text;
    const target = onLastCharacter
      ? graphemes.segment(text).containing(text.length - 1)?.index ?? 0
      : text.length;
    if (character !== target) return [line, target];
    return line + 1 < document.lineCount ? [line + 1, 0] : [line, character];
  }
  if (character > 0) return [line, 0];
  return line > 0 ? [line - 1, end(line - 1)] : [line, character];
}

const graphemes = new Intl.Segmenter(undefined, { granularity: "grapheme" });

function activate(context, vscode = require("vscode")) {
  if (process.platform === "darwin" && vscode.workspace?.textDocuments) {
    try {
      context.subscriptions.push(serveBufferStatus(() => vscode.workspace.textDocuments));
    } catch (error) {
      console.warn("Machine Tools buffer status is unavailable:", error.message);
    }
  }
  async function openWorkingTreeDiff() {
    const editor = vscode.window.activeTextEditor;
    if (!editor) return;
    const tab = vscode.window.tabGroups.activeTabGroup.activeTab?.input;
    const diff = tab instanceof vscode.TabInputTextDiff ? tab : undefined;
    const modified = diff?.modified ?? editor.document.uri;
    if (diff && modified.scheme === "file" && gitResource(diff.original)?.ref === "~") {
      return vscode.commands.executeCommand("toggle.diff.renderSideBySide");
    }
    const resource = gitResource(modified);
    const workingFile = modified.scheme === "file"
      ? modified
      : typeof resource?.path === "string" && (resource.ref === "" || resource.ref === "~")
      ? vscode.Uri.file(resource.path)
      : undefined;
    if (!workingFile) return;
    const git = vscode.extensions.getExtension("vscode.git");
    const api = (git?.isActive ? git.exports : await git?.activate())?.getAPI(1);
    if (!api?.getRepository(workingFile)) {
      return vscode.window.showInformationMessage("This file is not in an open Git repository.");
    }
    // Use the index as the original and the actual editor document as the
    // modified side, without relying on whichever SCM entry is selected.
    return vscode.commands.executeCommand(
      "vscode.diff",
      api.toGitUri(workingFile, "~"),
      workingFile,
      `${basename(workingFile.fsPath)} (Working Tree)`,
      { preview: false },
    );
  }
  async function splitLineAtCaret() {
    const editor = vscode.window.activeTextEditor;
    if (!editor || editor.selections.length !== 1 || !editor.selection.isEmpty) return;
    const at = editor.selection.active;
    const text = editor.document.lineAt(at.line).text;
    const character = graphemes.segment(text).containing(at.character);
    const end = character ? character.index + character.segment.length : at.character;
    const split = new vscode.Position(at.line, end === text.length ? end : character?.index ?? at.character);
    const version = editor.document.version;
    const applied = await editor.edit(edit => edit.insert(split, "\n"), { undoStopBefore: true, undoStopAfter: true });
    if (
      applied && vscode.window.activeTextEditor === editor
      && editor.document.version === version + 1
    ) {
      editor.selection = new vscode.Selection(at, at);
    }
  }
  function moveToLineEdge(forward, onLastCharacter) {
    const editor = vscode.window.activeTextEditor;
    if (!editor) return;
    editor.selections = editor.selections.map(({ active }) => {
      const p = new vscode.Position(...lineEdge(editor.document, active, forward, onLastCharacter));
      return new vscode.Selection(p, p);
    });
    const p = editor.selection.active;
    editor.revealRange(new vscode.Range(p, p));
  }
  context.subscriptions.push(
    vscode.commands.registerCommand("machineTools.openWorkingTreeDiff", openWorkingTreeDiff),
    vscode.commands.registerCommand(
      "machineTools.lineEdgeForward",
      (options) => moveToLineEdge(true, options?.onLastCharacter === true),
    ),
    vscode.commands.registerCommand("machineTools.lineEdgeBackward", () => moveToLineEdge(false)),
    vscode.commands.registerCommand("machineTools.splitLineAtCaret", splitLineAtCaret),
  );
  function currentHunk(stage = false) {
    const editor = vscode.window.activeTextEditor;
    if (
      !editor || editor.document.uri.scheme !== "file"
      || editor.selections.length !== 1 || (!stage && !editor.selection.isEmpty)
    ) {
      return { error: "Use one caret in an editable working file." };
    }
    const tab = vscode.window.tabGroups.activeTabGroup.activeTab?.input;
    const inWorkingDiff = tab instanceof vscode.TabInputTextDiff
      && tab.modified.toString() === editor.document.uri.toString()
      && gitResource(tab.original)?.ref === "~";
    const inWorkingFile = !inWorkingDiff && tab instanceof vscode.TabInputText
      && tab.uri.toString() === editor.document.uri.toString();
    if (!inWorkingDiff && !inWorkingFile) {
      return { error: "Focus a working file or the modified side of its unstaged diff." };
    }
    let information;
    try {
      information = editor.diffInformation;
    } catch {
      return { error: "Machine Tools cannot read diff data. Check the proposed API setting and restart the editor." };
    }
    const { line, character } = editor.selection.active;
    if (inWorkingFile) {
      const diff = quickDiff(information, editor.document.uri);
      if (!diff) return { error: "No current working-tree diff. Wait for Git or open the unstaged diff." };
      return {
        editor,
        ...findHunk([diff], editor.document.uri.toString(), line + 1, character, editor.document, "", stage),
      };
    }
    const diff = compareDiff(information, tab);
    if (!diff) return { error: "No current working-tree diff. Wait for Git to refresh." };
    return {
      editor,
      ...findHunk([diff], editor.document.uri.toString(), line + 1, character, editor.document, "~", stage),
    };
  }
  function navigateChange(forward) {
    const editor = vscode.window.activeTextEditor;
    const tab = vscode.window.tabGroups.activeTabGroup.activeTab?.input;
    if (!editor) return;
    const uri = editor.document.uri.toString();
    const inDiff = tab instanceof vscode.TabInputTextDiff;
    const side = inDiff && tab.original.toString() === uri ? "original" : "modified";
    if (
      inDiff
        ? tab[side].toString() !== uri
        : !(tab instanceof vscode.TabInputText) || tab.uri.toString() !== uri
    ) return;
    let diff;
    try {
      diff = inDiff
        ? compareDiff(editor.diffInformation, tab)
        : quickDiff(editor.diffInformation, editor.document.uri);
    } catch {
      return vscode.window.showWarningMessage(
        "Machine Tools cannot read diff data. Fully restart the editor to load its diff permission.",
      );
    }
    if (!diff) {
      return vscode.window.showInformationMessage(
        inDiff
          ? "No current comparison. Wait for the diff to refresh."
          : "No current working-tree diff. Wait for Git or open the unstaged diff.",
      );
    }
    const at = editor.selection.active;
    const currentLine = at.line + 1;
    const atEofDeletion = currentLine === editor.document.lineCount
      && at.character === editor.document.lineAt(at.line).text.length
      && diff.changes.some(change => {
        const range = change[side];
        return range.startLineNumber === currentLine + 1 && range.endLineNumberExclusive === currentLine + 1;
      });
    const next = adjacentChange(diff.changes, currentLine + Number(atEofDeletion), forward, side);
    if (!next) return;
    const eof = next.startLineNumber > editor.document.lineCount;
    const line = Math.min(next.startLineNumber, editor.document.lineCount) - 1;
    const position = new vscode.Position(line, eof ? editor.document.lineAt(line).text.length : 0);
    editor.selection = new vscode.Selection(position, position);
    editor.revealRange(new vscode.Range(position, position));
  }
  context.subscriptions.push(
    vscode.commands.registerCommand("machineTools.nextWorkingChange", () => navigateChange(true)),
    vscode.commands.registerCommand("machineTools.previousWorkingChange", () => navigateChange(false)),
    vscode.commands.registerCommand("machineTools.stageWorkingHunk", () => {
      const result = currentHunk(true);
      if (result.error) return vscode.window.showWarningMessage(result.error);
      const { editor, change } = result;
      if (change.modified.startLineNumber === change.modified.endLineNumberExclusive) {
        // Hand Git the exact line change as the gutter action does. Its
        // caret-based command can miss the empty range in an inline diff.
        return vscode.commands.executeCommand("git.stageChange", editor.document.uri, [{
          originalStartLineNumber: change.original.startLineNumber,
          originalEndLineNumber: change.original.endLineNumberExclusive - 1,
          modifiedStartLineNumber: change.modified.startLineNumber - 1,
          modifiedEndLineNumber: 0,
        }], 0);
      }
      return vscode.commands.executeCommand("git.diff.stageHunk");
    }),
  );
  context.subscriptions.push(vscode.commands.registerCommand("machineTools.inspectGitHunk", () => {
    const result = currentHunk();
    if (result.error) return vscode.window.showInformationMessage(result.error);
    const { startLineNumber: start, endLineNumberExclusive: end } = result.change.modified;
    if (start === end) {
      return vscode.window.showInformationMessage(
        `Machine Tools: deletion before modified line ${start}. Nothing changed.`,
      );
    }
    return vscode.window.showInformationMessage(
      `Machine Tools: hunk at modified lines ${start}–${end - 1}. Nothing changed.`,
    );
  }));
  context.subscriptions.push(vscode.commands.registerCommand("machineTools.revertGitHunk", async () => {
    const result = currentHunk();
    if (result.error) return vscode.window.showWarningMessage(result.error);
    const { editor, change, original } = result;
    const { document } = editor;
    const { uri, version } = document;
    if (vscode.workspace.getConfiguration("files", document).get("autoSave") !== "off") {
      return vscode.window.showWarningMessage("Turn off Auto Save before reverting a hunk with Machine Tools.");
    }
    const line = editor.selection.active;
    const base = await vscode.workspace.openTextDocument(original);
    const key = hunk => JSON.stringify([hunk.original, hunk.modified]);
    const latest = currentHunk();
    if (
      latest.error || latest.editor !== editor || document.version !== version
      || !editor.selection.active.isEqual(line) || latest.original.toString() !== original.toString()
      || key(latest.change) !== key(change)
      || vscode.workspace.getConfiguration("files", document).get("autoSave") !== "off"
    ) {
      return vscode.window.showWarningMessage("The hunk changed. No edit was made.");
    }
    const a = change.original, b = change.modified;
    const aCount = a.endLineNumberExclusive - a.startLineNumber;
    const bCount = b.endLineNumberExclusive - b.startLineNumber;
    if (
      aCount < 0 || bCount < 0 || a.startLineNumber < 1 || b.startLineNumber < 1
      || base.eol !== document.eol
    ) {
      return vscode.window.showWarningMessage(
        "This hunk has an unsupported file boundary or line ending. Use the gutter arrow.",
      );
    }
    const range = h => new vscode.Range(h.startLineNumber - 1, 0, h.endLineNumberExclusive - 1, 0);
    let target, text;
    if (
      bCount === 0 && aCount > 0 && a.startLineNumber <= base.lineCount
      && a.endLineNumberExclusive <= base.lineCount + 1 && b.startLineNumber <= document.lineCount + 1
    ) {
      // Empty modified ranges are insertion points. End-of-file anchors lack a
      // following line, so insert at the last line's end with the original EOL.
      const at = b.startLineNumber - 1;
      const sourceRunsToEnd = a.endLineNumberExclusive === base.lineCount + 1;
      const emptyFile = document.lineCount === 1 && document.lineAt(0).text === "";
      if (at < document.lineCount && !sourceRunsToEnd) {
        target = range(b);
        text = base.getText(range(a));
      } else if (sourceRunsToEnd && (at === document.lineCount || emptyFile)) {
        const before = document.lineAt(document.lineCount - 1).text.length;
        const tail = base.lineAt(base.lineCount - 1).text.length;
        target = new vscode.Range(document.lineCount - 1, before, document.lineCount - 1, before);
        const source = new vscode.Range(a.startLineNumber - 1, 0, base.lineCount - 1, tail);
        const eol = document.eol === vscode.EndOfLine.CRLF ? "\r\n" : "\n";
        text = (emptyFile ? "" : eol) + base.getText(source);
      }
    } else if (
      bCount > 0 && a.endLineNumberExclusive <= base.lineCount
      && b.endLineNumberExclusive <= document.lineCount
    ) {
      target = range(b);
      text = base.getText(range(a));
    }
    if (!target) {
      return vscode.window.showWarningMessage("This hunk has an unsupported file boundary. Use the gutter arrow.");
    }
    const applied = await editor.edit(edit => edit.replace(target, text), {
      undoStopBefore: true,
      undoStopAfter: true,
    });
    return applied
      ? vscode.window.showInformationMessage("Machine Tools: reverted one hunk in the editor. Not saved.")
      : vscode.window.showWarningMessage("Cursor declined the edit. Nothing changed.");
  }));
}

module.exports = { activate, adjacentChange, findHunk, lineEdge, quickDiff };
