import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { pendingRetirements } from "./retirements";
import { manifest, type WebApp } from "./safari-web-apps";

const root = join(import.meta.dir, "..");
const policyPath = join(root, "config/desktop-apps.json");
type App = { name: string; id: string };
type Policy = { manual: App[]; retired: (App | WebApp)[]; ignore: string[]; remove: string[] };
const policy: Policy = JSON.parse(readFileSync(policyPath, "utf8"));
const webApps: WebApp[] = JSON.parse(readFileSync(manifest, "utf8"));
const mode = process.argv[2];
const stateDir = join(process.env.XDG_STATE_HOME ?? join(homedir(), ".local/state"), "machine");
const pending = join(stateDir, "sync-review.pending");

function run(...args: string[]) {
  return execFileSync("just", args, { cwd: root, encoding: "utf8" });
}

function validate() {
  pendingRetirements();
  if (![policy.remove, policy.manual, policy.retired, policy.ignore].every(Array.isArray)) {
    throw new Error("Invalid desktop app policy.");
  }
  const keys = new Set<string>();
  for (const app of [...policy.manual, ...webApps, ...policy.retired]) {
    const key = "id" in app ? app.id : app.name;
    const ignored = "id" in app ? `app.${app.id}` : `web.${app.name}`;
    if (policy.ignore.includes(ignored)) throw new Error(`Conflicting ignore decision for ${app.name}`);
    if (!key || !app.name || keys.has(key)) throw new Error(`Duplicate or invalid app decision for ${app.name}`);
    keys.add(key);
  }
  const modules = readFileSync(join(root, "modules/apps.nix"), "utf8");
  const extensions = ["", ".code", ".cursor"].map(suffix =>
    readFileSync(join(root, `home/.dotfiles/vscode-family/extensions${suffix}.txt`), "utf8").split("\n")
  );
  const local = readFileSync(join(root, "config/editor-extensions/local-only.txt"), "utf8").split("\n");
  const ignored = new Set<string>();
  for (const key of policy.ignore) {
    if (
      !/^(?:app\.[\w.-]+|web\..+|editor\.[\w-]+\.[\w.-]+|homebrew\.(?:formula|cask)\.[\w@+./-]+)$/.test(key)
      || ignored.has(key)
    ) throw new Error(`Invalid or duplicate ignore entry: ${key}`);
    ignored.add(key);
    if (key.startsWith("editor.")) {
      const id = key.slice("editor.".length).toLowerCase();
      if (extensions.flat().some(item => item.trim().toLowerCase() === id)) {
        throw new Error(`Cannot ignore a declared extension: ${key}`);
      }
      local.push(id);
    }
    if (key.startsWith("homebrew.")) {
      const name = key.split(".").slice(2).join(".");
      if (modules.includes(`"${name}"`) || modules.includes(`/${name}"`)) {
        throw new Error(`Cannot ignore a declared package: ${key}`);
      }
    }
  }
  const seen = new Set<string>();
  for (const key of policy.remove) {
    const match = /^(homebrew\.(?:formula|cask)|editor\.(?:VS Code|Grok Build))\.([\w@+./-]+)$/.exec(key);
    if (!match || seen.has(key)) throw new Error(`Invalid or duplicate removal ${key}`);
    seen.add(key);
    const [, owner, name] = match;
    const editor = owner === "editor.VS Code" ? 1 : 2;
    const tracked = owner.startsWith("editor.")
      ? [...extensions[0], ...extensions[editor], ...local].some(id => id.trim().toLowerCase() === name.toLowerCase())
      : modules.includes(`"${name}"`) || modules.includes(`/${name}"`);
    if (tracked || ignored.has(key)) throw new Error(`Cannot remove a declared or ignored item: ${key}`);
  }
}

function candidates() {
  const output = run("_prune-homebrew-diff") + run("_prune-editor-extensions-diff");
  return output.split("\n").filter(Boolean).map(line => {
    const match = /^\[DIFF\] (.+): current=installed -> repo=absent \(prune candidate\)$/.exec(line);
    if (!match) throw new Error(`Unexpected prune output: ${line}`);
    return match[1];
  });
}

function yesNo(question: string) {
  while (true) {
    const answer = prompt(`${question} [y/n] `)?.toLowerCase();
    if (answer === "y" || answer === "n") return answer === "y";
    if (answer === undefined) throw new Error("Review interrupted.");
  }
}

function previewImport(scope: string) {
  const items: string[] = [];
  if (scope === "all" || scope === "apps") {
    const apps = execFileSync("bun", ["scripts/desktop-apps.ts", "diff"], { cwd: root, encoding: "utf8" });
    items.push(...apps.split("\n").filter(line => line.startsWith("[REVIEW]")));
    items.push(...candidates());
  }
  if (scope === "all") {
    const settings = run("diff", "settings");
    for (const line of settings.split("\n")) {
      if (line.startsWith("[UNVERIFIED]")) console.log(line);
      if (!line.startsWith("[DIFF] ") || line.includes("current=<unset>") || line.includes("current=\"<unset>\"")) {
        continue;
      }
      if (/^\[DIFF\] (codex\.|claude-|.*-settings\.|.*-config\.)/.test(line)) {
        items.push(line.split(": current=")[0]);
      }
    }
    const rows = JSON.parse(execFileSync("bun", ["scripts/repo-settings-import.ts", root, "--json"], {
      cwd: root,
      encoding: "utf8",
    }));
    for (const row of rows) {
      if (row.id === "docker-settings-store") continue;
      for (const key of row.only_live_keys ?? []) items.push(`${row.id}.${key}`);
      if (row.status === "json_differs") items.push(row.id);
    }
    items.push("Thaw · Ro Machine Current, if you have a new export");
    items.push("Browser extensions · check access during review");
  }
  console.log("Import candidates");
  for (const item of new Set(items)) console.log(`  ${item}`);
  if (prompt("Press Enter to review each item, or type q to stop: ") !== "") process.exit(2);
}

function choose() {
  if (!process.stdin.isTTY) throw new Error("Run just review-out in an interactive terminal.");
  const report = run("diff");
  const changes = new Set<string>();
  const extras: string[] = [];
  for (const line of report.split("\n")) {
    if (line.startsWith("[UNVERIFIED]")) console.log(line);
    if (!line.startsWith("[DIFF] ")) continue;
    const label = line.slice(7).split(": current=")[0];
    if (line.endsWith("(prune candidate)")) extras.push(label);
    else if (!label.startsWith("browser.") || !line.endsWith("repo=<absent>")) changes.add(label);
  }
  const retired = run("_retired-apps").trim();
  for (const label of changes) console.log(`Apply   ${label}`);
  for (const key of extras) console.log(`Remove? ${key}`);
  if (retired) console.log(retired);
  if (!changes.size && !extras.length && !retired) {
    console.log("No outgoing changes.");
    return;
  }
  if (prompt("Press Enter to review each item, or type q to stop: ") !== "") return;
  // Store only a local marker. A system switch cannot selectively skip a
  // declined setting, so an incomplete review must stop the full sync.
  mkdirSync(stateDir, { recursive: true });
  writeFileSync(pending, "Review outgoing changes with just review-out.\n");
  let deferred = false;
  for (const label of changes) {
    if (!yesNo(`Apply ${label}?`)) deferred = true;
  }
  for (const line of retired.split("\n").filter(Boolean)) {
    if (!yesNo(`${line} during sync?`)) deferred = true;
  }
  const choices = new Set(policy.remove);
  for (const key of extras) {
    if (yesNo(`Remove ${key} during sync?`)) choices.add(key);
    else choices.delete(key);
    policy.remove = [...choices].sort();
    validate();
    writeFileSync(policyPath, JSON.stringify(policy, null, 2) + "\n");
  }
  if (deferred) {
    console.log("Sync paused. Resolve the declined settings and run just review-out again.");
  } else {
    rmSync(pending);
    console.log("Saved removal choices. Run just prepare to review them.");
  }
}

function importPackages() {
  if (!process.stdin.isTTY) throw new Error("Run just import-from-machine apps in an interactive terminal.");
  for (const key of candidates()) {
    const [owner, kind, ...parts] = key.split(".");
    const name = parts.join(".");
    if (!/^[a-zA-Z0-9@._+/-]+$/.test(name)) throw new Error(`Invalid package name: ${name}`);
    if (!yesNo(`Track ${key} in the repo?`)) continue;
    if (owner === "homebrew") {
      const file = join(root, "modules/apps.nix");
      const text = readFileSync(file, "utf8");
      const section = kind === "cask" ? "    casks = [\n" : "    brews = [\n";
      if (!text.includes(section)) throw new Error(`Cannot locate the ${kind} list in modules/apps.nix.`);
      writeFileSync(file, text.replace(section, section + `      "${name}"\n`));
    } else {
      const editor = kind === "VS Code" ? "code" : "cursor";
      const file = join(root, `home/.dotfiles/vscode-family/extensions.${editor}.txt`);
      const text = readFileSync(file, "utf8");
      writeFileSync(file, text.trimEnd() + (text.trim() ? "\n" : "") + name + "\n");
    }
    policy.remove = policy.remove.filter(item => item !== key);
    writeFileSync(policyPath, JSON.stringify(policy, null, 2) + "\n");
  }
}

validate();
if (mode === "choose") choose();
else if (mode === "preview") previewImport(process.argv[3]);
else if (mode === "import") importPackages();
else if (mode === "plan") {
  if (existsSync(pending)) throw new Error("Incomplete outgoing review. Run just review-out before syncing.");
  const selected = candidates().filter(key => policy.remove.includes(key));
  for (const key of selected) console.log(`Remove ${key}`);
  process.stdout.write(run("_retired-apps"));
} else if (mode !== "validate") throw new Error("Expected import, choose, plan or validate.");
