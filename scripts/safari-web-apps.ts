import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

export type WebApp = { name: string; url: string };
export const manifest = join(import.meta.dir, "../config/safari-web-apps.json");
const applications = join(homedir(), "Applications");

function startURL(raw: string): string {
  const url = new URL(raw);
  if (url.protocol !== "https:" || url.username || url.password) {
    throw new Error("Expected an HTTPS URL without credentials.");
  }
  // Drop query parameters and fragments from signed-in pages.
  return url.origin + url.pathname;
}

export function installed(): WebApp[] {
  const apps: WebApp[] = [];
  if (!existsSync(applications)) return apps;
  for (const app of readdirSync(applications).sort()) {
    if (!app.endsWith(".app")) continue;
    const info = join(applications, app, "Contents/Info.plist");
    if (!existsSync(info)) continue;
    const result = spawnSync("/usr/bin/plutil", ["-convert", "json", "-o", "-", info], { encoding: "utf8" });
    if (result.status !== 0) throw new Error(`Cannot read ${app} metadata.`);
    const bundle = JSON.parse(result.stdout);
    if (!bundle.CFBundleIdentifier?.startsWith("com.apple.Safari.WebApp.")) continue;
    apps.push({ name: basename(app, ".app"), url: startURL(bundle.Manifest.start_url) });
  }
  return apps;
}

function capture() {
  const policy = JSON.parse(readFileSync(join(import.meta.dir, "../config/desktop-apps.json"), "utf8"));
  const apps = installed().filter(app => !policy.ignore.includes(`web.${app.name}`));
  const output = JSON.stringify(apps, null, 2) + "\n";
  if (existsSync(manifest) && readFileSync(manifest, "utf8") === output) {
    console.log("Safari web apps already match the repo.");
    return;
  }
  const saved: WebApp[] = existsSync(manifest) ? JSON.parse(readFileSync(manifest, "utf8")) : [];
  for (const app of apps) {
    const index = saved.findIndex(item => item.name === app.name);
    if (saved[index]?.url === app.url) continue;
    if (prompt(`Track ${app.name} at ${app.url}? [y/N] `)?.toLowerCase() !== "y") continue;
    if (index === -1) saved.push(app);
    else saved[index] = app;
    saved.sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    writeFileSync(manifest, JSON.stringify(saved, null, 2) + "\n");
  }
}

function missing(apps: WebApp[]): WebApp[] {
  const existing = new Map(installed().map(app => [app.name, app.url]));
  return apps.filter(({ name, url }) => {
    if (!name || basename(name) !== name || startURL(url) !== url) throw new Error("Invalid Safari web app recipe.");
    if (existing.has(name) && existing.get(name) !== url) {
      throw new Error(`${name} already exists with a different start URL. Review it in Safari.`);
    }
    return !existing.has(name);
  });
}

function setup(app: WebApp) {
  const { name, url } = app;
  if (prompt(`Open ${name} in Safari to create it? [y/N] `)?.toLowerCase() !== "y") return;
  if (!missing([app]).length) return;
  console.log(`In Safari, name the app "${name}" and click Add.`);
  const helper = join(import.meta.dir, "safari-add-to-dock.applescript");
  const result = spawnSync("/usr/bin/osascript", [helper, url], { stdio: "inherit" });
  if (result.status !== 0) console.log("Open the intended page and choose File > Add to Dock manually.");
  prompt("Press Enter after adding the app: ");
  console.log(
    missing([app]).length ? `[PENDING] ${name} is still missing. Rerun setup to retry.` : `Verified ${name}.`,
  );
}

if (import.meta.main) {
  const mode = process.argv[2];
  if (mode === "capture") {
    capture();
  } else if (mode === "check" || mode === "apply") {
    const apps: WebApp[] = JSON.parse(readFileSync(manifest, "utf8"));
    for (const app of missing(apps)) {
      console.log(`[DIFF] safari.web-app.${app.name}: missing`);
      if (mode === "apply") setup(app);
    }
  } else {
    throw new Error("Usage: bun scripts/safari-web-apps.ts capture|check|apply");
  }
}
