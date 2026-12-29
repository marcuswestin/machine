"use strict";

const assert = require("node:assert/strict");
const { test } = require("node:test");
const { activate, adjacentChange, findHunk, lineEdge, quickDiff } = require("./extension");
const { addProposal } = require("./runtime-args");

const original = { scheme: "git", query: "{\"ref\":\"~\"}", toString: () => "git:original" };
const modified = { scheme: "file", toString: () => "file:modified" };
const range = (start, end) => ({ startLineNumber: start, endLineNumberExclusive: end });
const a = { original: range(5, 6), modified: range(5, 6) };
const b = { original: range(55, 56), modified: range(55, 56) };
const diff = { isStale: false, original, modified, changes: [a, b] };

test("opens the editable index-to-working-file diff, including from a staged diff", async () => {
  const file = { scheme: "file", fsPath: "/repo/sample.txt" };
  const index = { scheme: "git", query: JSON.stringify({ ref: "", path: file.fsPath }) };
  const baseline = { scheme: "git", query: JSON.stringify({ ref: "~", path: file.fsPath }) };
  const head = { scheme: "git", query: JSON.stringify({ ref: "HEAD", path: file.fsPath }) };
  class TabInputTextDiff {
    constructor(original, modified) {
      Object.assign(this, { original, modified });
    }
  }
  const calls = [], commands = new Map(), activeTab = {};
  const editor = { document: { uri: file } };
  const api = {
    getRepository: uri => {
      assert.equal(uri, file);
      return {};
    },
    toGitUri: (uri, ref) => {
      assert.equal(uri, file);
      assert.equal(ref, "~");
      return baseline;
    },
  };
  activate({ subscriptions: [] }, {
    TabInputTextDiff,
    Uri: {
      file: path => {
        assert.equal(path, file.fsPath);
        return file;
      },
    },
    extensions: {
      getExtension: id => {
        assert.equal(id, "vscode.git");
        return { isActive: true, exports: { getAPI: () => api } };
      },
    },
    commands: {
      registerCommand: (id, command) => commands.set(id, command),
      executeCommand: (...args) => calls.push(args),
    },
    window: { activeTextEditor: editor, tabGroups: { activeTabGroup: { activeTab } } },
  });
  const run = commands.get("machineTools.openWorkingTreeDiff");
  const expected = ["vscode.diff", baseline, file, "sample.txt (Working Tree)", { preview: false }];
  await run();
  assert.deepEqual(calls.pop(), expected);
  activeTab.input = new TabInputTextDiff(head, index);
  editor.document.uri = index;
  await run();
  assert.deepEqual(calls.pop(), expected);
  activeTab.input = new TabInputTextDiff(baseline, file);
  await run();
  assert.deepEqual(calls.pop(), ["toggle.diff.renderSideBySide"]);
});

test("line-edge movement crosses only when already at the edge", () => {
  const lines = ["  one", "", "two 😊"];
  const doc = { lineCount: lines.length, lineAt: n => ({ text: lines[n] }) };
  const move = (line, character, forward) => lineEdge(doc, { line, character }, forward);
  assert.deepEqual(move(0, 2, true), [0, 5]);
  assert.deepEqual(move(0, 5, true), [1, 0]);
  assert.deepEqual(move(1, 0, true), [2, 0]);
  assert.deepEqual(move(2, 0, true), [2, 6]);
  assert.deepEqual(move(2, 6, true), [2, 6]);
  assert.deepEqual(move(2, 6, false), [2, 0]);
  assert.deepEqual(move(2, 0, false), [1, 0]);
  assert.deepEqual(move(1, 0, false), [0, 5]);
  assert.deepEqual(move(0, 5, false), [0, 0]);
  assert.deepEqual(move(0, 0, false), [0, 0]);
});

test("Normal mode uses the last character as the forward edge", () => {
  const lines = ["ab👩‍💻", "", "end"];
  const doc = { lineCount: lines.length, lineAt: n => ({ text: lines[n] }) };
  const move = (line, character) => lineEdge(doc, { line, character }, true, true);
  assert.deepEqual(move(0, 0), [0, 2]);
  assert.deepEqual(move(0, 2), [1, 0]);
  assert.deepEqual(move(1, 0), [2, 0]);
  assert.deepEqual(move(2, 0), [2, 2]);
  assert.deepEqual(move(2, 2), [2, 2]);
});

test("inserts exactly one undoable newline and leaves the caret before it", async () => {
  const commands = new Map();
  const at = { line: 0, character: 3 };
  let inserted;
  class Selection {
    constructor(anchor, active) {
      Object.assign(this, { anchor, active, isEmpty: true });
    }
  }
  const editor = {
    selection: new Selection(at, at),
    selections: [new Selection(at, at)],
    document: { version: 1, lineAt: () => ({ text: "abc👩‍💻def" }) },
    async edit(edit, opts) {
      assert.deepEqual(opts, { undoStopBefore: true, undoStopAfter: true });
      edit({
        insert: (position, text) => {
          inserted = [position, text];
        },
      });
      this.document.version++;
      this.selection = new Selection({ line: 1, character: 0 }, { line: 1, character: 0 });
      return true;
    },
  };
  activate({ subscriptions: [] }, {
    Selection,
    Position: class Position {
      constructor(line, character) {
        Object.assign(this, { line, character });
      }
    },
    commands: { registerCommand: (id, command) => commands.set(id, command) },
    window: { activeTextEditor: editor },
  });
  await commands.get("machineTools.splitLineAtCaret")();
  assert.equal(inserted[0].line, 0);
  assert.equal(inserted[0].character, 3);
  assert.equal(inserted[1], "\n");
  assert.equal(editor.selection.active, at);
  at.character = 10;
  await commands.get("machineTools.splitLineAtCaret")();
  assert.equal(inserted[0].character, 11);
  assert.equal(editor.selection.active, at);
  at.character = 11;
  await commands.get("machineTools.splitLineAtCaret")();
  assert.equal(inserted[0].character, 11);
});

test("selects exactly one fresh unstaged hunk", () => {
  assert.deepEqual(findHunk([diff], "file:modified", 5), { change: a, original });
  assert.deepEqual(findHunk([diff], "file:modified", 55), { change: b, original });
  assert.ok(findHunk([diff], "file:modified", 6).error);
  assert.ok(findHunk([diff, diff], "file:modified", 5).error);
  assert.ok(findHunk([{ ...diff, isStale: true }], "file:modified", 5).error);
  assert.ok(findHunk([{ ...diff, original: { ...original, query: "{\"ref\":\"HEAD\"}" } }], "file:modified", 5).error);
});

test("regular-file actions use the index snapshot, never the HEAD decoration", () => {
  const uri = { ...modified, fsPath: "/repo/sample.txt" };
  const index = { ...original, query: "{\"ref\":\"\",\"path\":\"/repo/sample.txt\"}" };
  const head = { ...original, query: "{\"ref\":\"HEAD\",\"path\":\"/repo/sample.txt\"}" };
  const indexDiff = { ...diff, original: index, modified: uri };
  const headDiff = { ...diff, original: head, modified: uri };
  assert.equal(quickDiff([headDiff, indexDiff], uri), indexDiff);
  assert.equal(quickDiff([headDiff], uri), undefined);
  assert.equal(quickDiff([{ ...indexDiff, isStale: true }], uri), undefined);
  assert.equal(quickDiff([diff, indexDiff], uri), undefined);
  assert.deepEqual(adjacentChange(indexDiff.changes, 5, true), b.modified);
  assert.deepEqual(adjacentChange(indexDiff.changes, 55, false), a.modified);
});

test("a boundary press never wraps, including a file with one hunk", () => {
  assert.equal(adjacentChange([a, b], 55, true), undefined);
  assert.equal(adjacentChange([a, b], 5, false), undefined);
  assert.equal(adjacentChange([a, b], 58, true), undefined);
  assert.equal(adjacentChange([a, b], 1, false), undefined);
  assert.equal(adjacentChange([a], 5, true), undefined);
  assert.equal(adjacentChange([a], 5, false), undefined);
});

test("adds only the Machine Tools runtime permission without rewriting existing settings", () => {
  const input = "{\n// keep\n\"url\":\"https://example.org\",\n\"enable-proposed-api\":[\"other\",],\n}";
  const output = addProposal(input);
  assert.equal(output, input.replace("[\"other\",]", "[\"machine-local.machine-tools\", \"other\",]"));
  assert.equal(addProposal(output), output);
  assert.throws(() => addProposal("{\"enable-proposed-api\":true}"));
  assert.throws(() => addProposal("{\"enable-proposed-api\":[],\"enable-proposed-api\":[]}"));
});

function editorTest(
  {
    change = a,
    autoSave = "off",
    afterOpen = () => {},
    caret = [4, 0],
    lineCount = 61,
    baseLineCount = 61,
    editorLineText = "remaining",
    baseLineText = "staged",
    baseText = "5\n",
    isDirty = false,
    isStale = false,
    plain = false,
    originalSide = false,
  } = {},
) {
  const commands = new Map(), edits = [], calls = [];
  const position = { line: caret[0], character: caret[1], isEqual: other => other === position };
  const selection = { isEmpty: true, active: position };
  const uri = { ...modified, fsPath: "/repo/sample.txt" };
  const index = { ...original, query: "{\"ref\":\"\",\"path\":\"/repo/sample.txt\"}" };
  const document = { uri, version: 1, lineCount, eol: 1, isDirty, lineAt: () => ({ text: editorLineText }) };
  const editor = {
    document: originalSide ? { ...document, uri: original } : document,
    selection,
    selections: [selection],
    revealRange() {},
    diffInformation: [{ ...diff, modified: uri, original: plain ? index : original, isStale, changes: [change, b] }],
    edit: async (edit, options) => {
      edit({ replace: (range, text) => edits.push({ range, text, options }) });
      return true;
    },
  };
  class TabInputTextDiff {
    constructor() {
      this.original = original;
      this.modified = uri;
    }
  }
  class TabInputText {
    constructor() {
      this.uri = uri;
    }
  }
  class Range {
    constructor(startLine, startColumn, endLine, endColumn) {
      this.values = [startLine, startColumn, endLine, endColumn];
    }
  }
  const vscode = {
    TabInputTextDiff,
    TabInputText,
    Range,
    EndOfLine: { CRLF: 2 },
    Position: class Position {
      constructor(line, character) {
        Object.assign(this, { line, character });
      }
    },
    Selection: class Selection {
      constructor(_anchor, active) {
        Object.assign(this, { active, isEmpty: true });
      }
    },
    commands: {
      registerCommand: (id, command) => commands.set(id, command),
      executeCommand: (...args) => calls.push(args),
    },
    window: {
      activeTextEditor: editor,
      tabGroups: { activeTabGroup: { activeTab: { input: plain ? new TabInputText() : new TabInputTextDiff() } } },
      showInformationMessage() {},
      showWarningMessage() {},
    },
    workspace: {
      getConfiguration: () => ({ get: () => autoSave }),
      openTextDocument: async source => {
        if (plain) assert.equal(source, index);
        afterOpen(document);
        return {
          lineCount: baseLineCount,
          eol: 1,
          lineAt: () => ({ text: baseLineText }),
          getText: r => r.values[0] === r.values[2] && r.values[1] === r.values[3] ? "" : baseText,
        };
      },
    },
  };
  activate({ subscriptions: [] }, vscode);
  return {
    editor,
    edits,
    calls,
    run: commands.get("machineTools.revertGitHunk"),
    next: commands.get("machineTools.nextWorkingChange"),
    previous: commands.get("machineTools.previousWorkingChange"),
    stage: commands.get("machineTools.stageWorkingHunk"),
  };
}

test("hunk shortcuts stay at the boundaries in the file and both diff panes", () => {
  const change = { ...a, original: range(7, 8) };
  for (const options of [{ plain: true }, {}, { originalSide: true }]) {
    const { editor, next, previous } = editorTest({ ...options, caret: [0, 0], change });
    previous();
    assert.equal(editor.selection.active.line, 0);
    next();
    const firstLine = options.originalSide ? 6 : 4;
    assert.equal(editor.selection.active.line, firstLine);
    previous();
    assert.equal(editor.selection.active.line, firstLine);
    next();
    assert.equal(editor.selection.active.line, 54);
    next();
    assert.equal(editor.selection.active.line, 54);
    previous();
    assert.equal(editor.selection.active.line, firstLine);
  }
});

test("stage passes only the deletion below the marker to the Git gutter command", async () => {
  const change = { original: range(5, 6), modified: range(5, 5) };
  for (const plain of [false, true]) {
    const { editor, stage, calls, edits } = editorTest({ change, caret: [4, 1], plain, isDirty: true });
    await stage();
    assert.deepEqual(calls, [["git.stageChange", editor.document.uri, [{
      originalStartLineNumber: 5,
      originalEndLineNumber: 5,
      modifiedStartLineNumber: 4,
      modifiedEndLineNumber: 0,
    }], 0]]);
    assert.deepEqual(edits, []);
  }
  const stale = editorTest({ change, caret: [4, 1], isStale: true });
  await stale.stage();
  assert.deepEqual(stale.calls, []);
});

test("a regular unsaved file can stage through Git and revert from the index", async () => {
  const { run, stage, calls, edits } = editorTest({ plain: true, isDirty: true, baseText: "staged\n" });
  await stage();
  assert.deepEqual(calls, [["git.diff.stageHunk"]]);
  await run();
  assert.equal(edits.length, 1);
  assert.equal(edits[0].text, "staged\n");
  const stale = editorTest({ plain: true, isDirty: true, isStale: true });
  await stale.stage();
  await stale.run();
  assert.deepEqual(stale.calls, []);
  assert.deepEqual(stale.edits, []);
});

test("issues one undoable edit and no save for replacements and green insertions", async () => {
  for (const [change, text] of [[a, "5\n"], [{ ...a, original: range(5, 5) }, ""]]) {
    const { run, edits } = editorTest({ change });
    await run();
    assert.equal(edits.length, 1);
    assert.deepEqual(edits[0].range.values, [4, 0, 5, 0]);
    assert.equal(edits[0].text, text);
    assert.deepEqual(edits[0].options, { undoStopBefore: true, undoStopAfter: true });
  }
});

test("refuses Auto Save and refuses a document that changes while reading the original", async () => {
  for (const options of [{ autoSave: "afterDelay" }, { afterOpen: doc => doc.version++ }]) {
    const { run, edits } = editorTest(options);
    await run();
    assert.deepEqual(edits, []);
  }
});

test("reverts only the caret hunk in a dirty buffer, but never uses a stale diff", async () => {
  for (const isStale of [false, true]) {
    const { run, edits } = editorTest({ isDirty: true, isStale, baseText: "staged\n" });
    await run();
    assert.equal(edits.length, isStale ? 0 : 1);
    if (!isStale) {
      assert.deepEqual(edits[0].range.values, [4, 0, 5, 0]);
      assert.equal(edits[0].text, "staged\n");
    }
  }
});

test("restores only staged text for a deletion at either boundary caret", async () => {
  const change = { original: range(5, 6), modified: range(5, 5) };
  for (const caret of [[4, 0], [3, 9]]) {
    const { run, edits } = editorTest({ change, caret, baseText: "staged\n" });
    await run();
    assert.equal(edits.length, 1);
    assert.deepEqual(edits[0].range.values, [4, 0, 4, 0]);
    assert.equal(edits[0].text, "staged\n");
    assert.deepEqual(edits[0].options, { undoStopBefore: true, undoStopAfter: true });
  }
  const { run, edits } = editorTest({ change, caret: [4, 1] });
  await run();
  assert.deepEqual(edits, []);
  const document = { lineCount: 61, lineAt: () => ({ text: "remaining" }) };
  assert.ok(findHunk([{ ...diff, changes: [change, a] }], "file:modified", 5, 0, document).error);
});

test("restores a deletion at end of file without adding a trailing newline", async () => {
  const change = { original: range(2, 3), modified: range(2, 2) };
  const { run, edits } = editorTest({ change, caret: [0, 9], lineCount: 1, baseLineCount: 2, baseText: "staged" });
  await run();
  assert.equal(edits.length, 1);
  assert.deepEqual(edits[0].range.values, [0, 9, 0, 9]);
  assert.equal(edits[0].text, "\nstaged");
});
