import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, renameSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

const root = join(import.meta.dir, "..");
const output = join(root, "inventory-global/discovery");
const path = join(output, "app-activity.json");
const folders = [
  "/Applications",
  join(homedir(), "Applications"),
  "/System/Applications",
  "/System/Applications/Utilities",
];
const now = Date.now();
const cutoff = now - 30 * 86400000;
const apps = [];

for (const folder of folders) {
  if (!existsSync(folder)) continue;
  for (const entry of readdirSync(folder, { withFileTypes: true })) {
    if (!entry.isDirectory() || !entry.name.endsWith(".app") || entry.name.startsWith(".")) continue;
    const app = join(folder, entry.name);
    const info = join(app, "Contents/Info.plist");
    if (!existsSync(info)) continue;
    const bundle = spawnSync("/usr/bin/plutil", ["-extract", "CFBundleIdentifier", "raw", info], { encoding: "utf8" });
    if (bundle.status !== 0) continue;
    const usage = spawnSync("/usr/bin/mdls", ["-name", "kMDItemUsedDates", "-name", "kMDItemUseCount", app], {
      encoding: "utf8",
    });
    const dates = new Set(Array.from(usage.stdout.matchAll(/"(\d{4}-\d\d-\d\d) /g), match => match[1]));
    const count = usage.stdout.match(/kMDItemUseCount\s*= (\d+)/);
    const days = [...dates].filter(date => Date.parse(date) >= cutoff);
    apps.push({
      name: basename(app, ".app"),
      id: bundle.stdout.trim(),
      daysUsed: dates.size ? days.length : null,
      spotlightCount: count ? Number(count[1]) : null,
      launchMentions: 0,
    });
  }
}

// Only the fixed log query is privileged. No raw event or command line is saved.
const args = [
  "show",
  "--last",
  "24h",
  "--style",
  "ndjson",
  "--predicate",
  "(process == \"launchservicesd\" OR process == \"runningboardd\") AND eventMessage CONTAINS[c] \"launch\"",
];
const log = process.argv[2] === "--sudo-log"
  ? spawnSync("/usr/bin/sudo", ["-n", "/usr/bin/log", ...args], { encoding: "utf8", maxBuffer: 32 * 1024 * 1024 })
  : spawnSync("/usr/bin/log", args, { encoding: "utf8", maxBuffer: 32 * 1024 * 1024 });
const ids = new Map(apps.map(app => [app.id, app]));
if (log.status === 0) {
  for (const line of log.stdout.split("\n")) {
    if (!line.startsWith("{")) continue;
    const message = JSON.parse(line).eventMessage;
    if (typeof message !== "string") continue;
    for (const token of new Set(message.match(/[\w-]+(?:\.[\w-]+)+/g))) {
      const app = ids.get(token);
      if (app) app.launchMentions++;
    }
  }
}
apps.sort((a, b) => (b.daysUsed ?? -1) - (a.daysUsed ?? -1) || a.name.localeCompare(b.name));
const report = {
  collected: new Date(now).toISOString(),
  spotlightWindowDays: 30,
  logWindowHours: 24,
  logStatus: log.status === 0 ? "available" : "unverified",
  apps,
};
mkdirSync(output, { recursive: true, mode: 0o700 });
const temp = path + "." + process.pid;
writeFileSync(temp, JSON.stringify(report, null, 2) + "\n", { mode: 0o600, flag: "wx" });
renameSync(temp, path);
console.log(`App activity: ${apps.length} apps, ${apps.filter(app => app.daysUsed !== null).length} with usage dates.`);
console.log(`Launch log: ${report.logStatus}. Local report: inventory-global/discovery/app-activity.json`);
