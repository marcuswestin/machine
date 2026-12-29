import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";
import { appArtifactPath } from "./doctor";
import { installed as installedWebApps, manifest, type WebApp } from "./safari-web-apps";

type App = { name: string; id: string };
type Bundle = App & { path: string; protected: boolean };
type Cask = { name: string; args?: { appdir?: string } };
type Artifact = { app?: unknown[]; uninstall?: { delete?: string[] }[] };
type Policy = { manual: App[]; retired: (App | WebApp)[]; ignore: string[]; remove: string[] };
const root = join(import.meta.dir, "..");
const policyPath = join(root, "config/desktop-apps.json");
const modules = join(root, "modules/apps.nix");
const policy: Policy = JSON.parse(readFileSync(policyPath, "utf8"));
const webApps: WebApp[] = JSON.parse(readFileSync(manifest, "utf8"));
const env = { ...process.env, HOMEBREW_NO_AUTO_UPDATE: "1", HOMEBREW_NO_INSTALL_FROM_API: "1" };

function read(command: string, args: string[]) {
  return execFileSync(command, args, { cwd: root, env, encoding: "utf8" }).trim();
}

function bundles(): Bundle[] {
  const result: Bundle[] = [];
  for (const folder of ["/Applications", join(homedir(), "Applications")]) {
    if (!existsSync(folder)) continue;
    for (const entry of readdirSync(folder, { withFileTypes: true })) {
      if (!entry.name.endsWith(".app") || entry.name.startsWith(".") || !entry.isDirectory()) continue;
      const path = join(folder, entry.name);
      const info = join(path, "Contents/Info.plist");
      if (!existsSync(info)) continue;
      const id = read("/usr/bin/plutil", ["-extract", "CFBundleIdentifier", "raw", info]);
      if (id.startsWith("com.apple.Safari.WebApp.")) continue;
      result.push({
        name: basename(path, ".app"),
        id,
        path,
        protected: id.startsWith("com.apple.") || existsSync(join(path, "Contents/_MASReceipt/receipt"))
          || read("/usr/sbin/pkgutil", ["--file-info", path]).includes("pkgid:"),
      });
    }
  }
  return result;
}

function inventory() {
  const host = process.env.MACHINE_HOST ?? "machine";
  const casks: Cask[] = JSON.parse(read("nix", [
    "eval",
    "--extra-experimental-features",
    "nix-command flakes",
    "--offline",
    "--no-write-lock-file",
    "--json",
    `.#darwinConfigurations.${host}.config.homebrew.casks`,
  ]));
  const prefix = read("brew", ["--prefix"]);
  const installed = new Set(
    read("brew", ["list", "--cask"]).split("\n").filter(Boolean)
      .map(token => basename(realpathSync(join(prefix, "Caskroom", token)))),
  );
  const managed = new Set<string>();
  const missing: string[] = [];
  const declared = new Set(casks.map(cask => basename(cask.name)));
  for (const token of new Set([...installed, ...declared])) {
    const receipt = join(prefix, "Caskroom", token, ".metadata/INSTALL_RECEIPT.json");
    const cask = casks.find(item => basename(item.name) === token);
    const artifacts: Artifact[] = existsSync(receipt)
      ? JSON.parse(readFileSync(receipt, "utf8")).uninstall_artifacts
      : JSON.parse(read("brew", ["info", "--cask", "--json=v2", cask?.name ?? token])).casks[0].artifacts;
    const paths: string[] = [];
    for (const artifact of artifacts) {
      if (artifact.app) {
        const path = appArtifactPath(artifact.app, cask?.args?.appdir ?? "/Applications");
        if (!path) throw new Error(`Unrecognized app artifact for ${token}`);
        paths.push(path);
      }
      for (const action of artifact.uninstall ?? []) {
        for (const path of [action.delete ?? []].flat()) {
          if (path.endsWith(".app")) paths.push(path);
        }
      }
    }
    for (const path of paths) managed.add(path);
    if (cask && paths.length && paths.every(path => !existsSync(path))) missing.push(cask.name);
  }
  const apps = bundles().filter(app => !policy.ignore.includes(`app.${app.id}`));
  const web = installedWebApps().filter(app => !policy.ignore.includes(`web.${app.name}`));
  const standalone = apps.filter(app => !app.protected && !managed.has(app.path));
  const candidates = standalone.filter(app =>
    !policy.manual.some(item => item.id === app.id)
    && !policy.retired.some(item => "id" in item && item.id === app.id)
  );
  const removals: string[] = [];
  for (const item of policy.retired) {
    if ("id" in item) {
      const match = standalone.find(app => app.id === item.id && app.name === item.name);
      if (match && !policy.manual.some(app => app.id === item.id)) removals.push(match.path);
    } else if (
      web.some(app => app.name === item.name && app.url === item.url)
      && !webApps.some(app => app.name === item.name)
    ) {
      removals.push(join(homedir(), "Applications", item.name + ".app"));
    }
  }
  return { apps, web, candidates, missing, removals, installed, declared };
}

function report(state: ReturnType<typeof inventory>) {
  for (const app of state.candidates) console.log(`[REVIEW] ${app.path} (${app.id})`);
  for (const app of state.web) {
    if (!webApps.some(item => item.name === app.name) && !policy.retired.some(item => item.name === app.name)) {
      console.log(`[REVIEW] Safari web app ${app.name}`);
    }
  }
  for (const name of state.missing) console.log(`[MISSING] Homebrew app ${name}`);
  for (const app of webApps) {
    if (!state.web.some(item => item.name === app.name)) console.log(`[MISSING] Safari web app ${app.name}`);
  }
  for (const app of policy.manual) {
    if (!state.apps.some(item => item.id === app.id)) console.log(`[MISSING] Manual install ${app.name}`);
  }
  for (const token of state.installed) {
    if (!state.declared.has(token) && !policy.ignore.includes(`homebrew.cask.${token}`)) {
      console.log(`[PRUNE] Homebrew cask ${token}`);
    }
  }
  for (const path of state.removals) console.log(`[PRUNE] Move to Trash ${path}`);
}

function save(path: string, data: unknown) {
  writeFileSync(path, JSON.stringify(data, null, 2) + "\n");
}

function reviewMissing(state: ReturnType<typeof inventory>) {
  for (const app of [...policy.manual]) {
    if (state.apps.some(item => item.id === app.id)) continue;
    if (prompt(`Retire missing app ${app.name} on other Macs? Type yes: `) !== "yes") continue;
    policy.retired.push(app);
    policy.manual.splice(policy.manual.indexOf(app), 1);
    save(policyPath, policy);
  }
  for (const token of state.missing) {
    const source = readFileSync(modules, "utf8");
    const line = `      "${token}"\n`;
    if (!source.includes(line)) {
      console.log(`Review ${token} manually in modules/apps.nix.`);
      continue;
    }
    if (prompt(`Remove missing ${token} from the repo? Type yes: `) === "yes") {
      writeFileSync(modules, source.replace(line, ""));
    }
  }
  for (const app of [...webApps]) {
    if (state.web.some(item => item.name === app.name)) continue;
    if (prompt(`Retire missing Safari web app ${app.name} on other Macs? Type yes: `) !== "yes") continue;
    policy.retired.push(app);
    webApps.splice(webApps.indexOf(app), 1);
    save(policyPath, policy);
    save(manifest, webApps);
  }
}

function choose(state: ReturnType<typeof inventory>, mode: string, name: string) {
  const matches = state.apps.filter(app =>
    app.name === name && (state.candidates.includes(app)
      || policy.manual.some(item => item.id === app.id))
  );
  if (matches.length !== 1) throw new Error("Choose one standalone app by its exact name from just diff apps.");
  const app = matches[0];
  const entry = { name: app.name, id: app.id };
  policy.manual = policy.manual.filter(item => item.id !== app.id);
  policy.retired = policy.retired.filter(item => !("id" in item && item.id === app.id));
  if (mode === "track") policy.manual.push(entry);
  else policy.retired.push(entry);
  save(policyPath, policy);
  console.log(`Recorded ${mode} for ${app.name}. Review the repo diff before committing.`);
}

const [mode, name] = process.argv.slice(2);
const state = inventory();
if (mode === "diff") report(state);
else if (mode === "import") {
  for (const app of state.candidates) {
    if (prompt(`Track ${app.name} as a manual installation? [y/N] `)?.toLowerCase() === "y") {
      choose(state, "track", app.name);
    }
  }
} else if (mode === "review") reviewMissing(state);
else if (mode === "track" || mode === "retire") choose(state, mode, name);
else if (mode === "plan" || mode === "apply") {
  for (const path of state.removals) {
    console.log(`[PRUNE] Move to Trash ${path}`);
    if (mode === "apply") {
      execFileSync("/usr/bin/osascript", [
        "-e",
        "on run argv",
        "-e",
        "tell application \"Finder\" to delete (POSIX file (item 1 of argv))",
        "-e",
        "end run",
        path,
      ]);
    }
  }
} else throw new Error("Expected diff, review, track, retire, plan or apply.");
