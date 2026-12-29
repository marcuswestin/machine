"use strict";

const fs = require("node:fs");
const path = require("node:path");

const key = "enable-proposed-api";
const extensionId = "machine-local.machine-tools";

function addProposal(source) {
  const tokens = [
    ...source.matchAll(/"(?:\\[\s\S]|[^"\\])*"|\/\/[^\r\n]*|\/\*[\s\S]*?\*\/|[{}\[\]:,]|[^\s{}\[\]:,"/]+|[^\s]/g),
  ]
    .filter(([value]) => !value.startsWith("//") && !value.startsWith("/*"));
  const normalized = tokens.filter(([value], index) => value !== "," || !["}", "]"].includes(tokens[index + 1]?.[0]))
    .map(([value]) => value).join(" ");
  const parsed = JSON.parse(normalized);
  if (!parsed || Array.isArray(parsed) || typeof parsed !== "object") {
    throw new Error("Expected an argv.json object");
  }
  let depth = 0;
  const candidates = [];
  for (let i = 0; i < tokens.length; i++) {
    const value = tokens[i][0];
    if (depth === 1 && value.startsWith("\"") && tokens[i + 1]?.[0] === ":" && JSON.parse(value) === key) {
      candidates.push(i);
    }
    if (value === "{" || value === "[") depth++;
    if (value === "}" || value === "]") depth--;
  }
  if (candidates.length > 1) throw new Error(`Duplicate ${key} keys in argv.json`);
  if (!candidates.length) {
    const position = tokens[0].index + 1;
    const comma = Object.keys(parsed).length ? "," : "";
    return source.slice(0, position) + `\n  "${key}": ["${extensionId}"]${comma}` + source.slice(position);
  }
  if (!Array.isArray(parsed[key]) || parsed[key].some(value => typeof value !== "string")) {
    throw new Error(`Expected an array of extension IDs for ${key}`);
  }
  if (parsed[key].includes(extensionId)) return source;
  const position = tokens[candidates[0] + 2].index + 1;
  const comma = parsed[key].length ? ", " : "";
  return source.slice(0, position) + JSON.stringify(extensionId) + comma + source.slice(position);
}

function update(file) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  let source = "{}\n", mode = 0o600, existed = false;
  try {
    file = fs.realpathSync(file);
    source = fs.readFileSync(file, "utf8");
    mode = fs.statSync(file).mode & 0o777;
    existed = true;
  } catch (error) {
    if (
      error.code !== "ENOENT" || fs.existsSync(file)
      || (() => {
        try {
          return fs.lstatSync(file).isSymbolicLink();
        } catch {
          return false;
        }
      })()
    ) throw error;
  }
  const updated = addProposal(source);
  if (updated === source) return;
  const temp = fs.mkdtempSync(path.join(path.dirname(file), ".machine-tools-argv-"));
  try {
    const replacement = path.join(temp, "argv.json");
    fs.writeFileSync(replacement, updated, { mode });
    if (existed ? fs.readFileSync(file, "utf8") !== source : fs.existsSync(file)) {
      throw new Error("argv.json changed concurrently; retry setup");
    }
    fs.renameSync(replacement, file);
  } finally {
    fs.rmSync(temp, { recursive: true });
  }
}

if (require.main === module) update(process.argv[2]);
module.exports = { addProposal };
