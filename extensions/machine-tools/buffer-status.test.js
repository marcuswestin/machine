"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { test } = require("node:test");
const { documentStatus, serveBufferStatus, queryBufferStatus } = require("./buffer-status");

const doc = (fsPath, isDirty, scheme = "file") => ({ uri: { fsPath, scheme }, isDirty });

test("checks matching files only and never reads buffer contents", t => {
  const dir = fs.mkdtempSync("/tmp/machine-tools-test-");
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, "photo.tao"), alias = path.join(dir, "alias.tao");
  fs.writeFileSync(file, "");
  fs.symlinkSync(file, alias);
  const dirty = {
    ...doc(file, true),
    getText() {
      assert.fail("Must not read text");
    },
  };
  assert.equal(documentStatus([dirty], alias), "dirty");
  assert.equal(documentStatus([doc(file, false), doc(alias, true, "git")], file), "clean");
  assert.equal(documentStatus([dirty], path.join(dir, "other.tao")), "not-open");
});

test("a real request checks all hosts, gives dirty priority, and fails closed", async t => {
  const dir = fs.mkdtempSync("/tmp/machine-tools-test-");
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, "photo.tao");
  assert.equal(await queryBufferStatus(file, dir), "unknown");
  let first = [], second = [];
  const a = serveBufferStatus(() => first, dir);
  const b = serveBufferStatus(() => second, dir);
  try {
    assert.equal(await queryBufferStatus(file, dir), "unknown");
    first = [doc(file, false)];
    assert.equal(await queryBufferStatus(file, dir), "clean");
    second = [doc(file, true)];
    assert.equal(await queryBufferStatus(file, dir), "dirty");
    second = [doc(file, false)];
    const silent = path.join(dir, `host-${process.pid}-00000000-0000-0000-0000-000000000000`);
    fs.writeFileSync(silent, "");
    assert.equal(await queryBufferStatus(file, dir, 125), "unknown");
    fs.unlinkSync(silent);
    assert.ok(fs.readdirSync(dir).every(name => name.startsWith("host-")));
  } finally {
    a.dispose();
    b.dispose();
  }
  assert.deepEqual(fs.readdirSync(dir), []);
});
