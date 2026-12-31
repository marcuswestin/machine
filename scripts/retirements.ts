import { lstatSync, readFileSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

type Retirement = { owner: string; type: "file" | "directory"; path: string };
const manifest = join(import.meta.dir, "../config/retirements.json");

export function retiredPaths(entries: Retirement[], home: string): string[] {
  const paths: string[] = [];
  const seen = new Set<string>();
  for (const { owner, type, path } of entries) {
    if (
      !owner || !["file", "directory"].includes(type) || !path
      || path.split("/").some(part => !part || part === "." || part === "..") || seen.has(path)
    ) {
      throw new Error(`Invalid retirement for ${owner}: ${path}`);
    }
    seen.add(path);
    const target = join(home, path);
    let stat;
    try {
      stat = lstatSync(target);
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT") continue;
      throw error;
    }
    // A renamed directory or symlink must never redirect cleanup into another app.
    const matches = type === "directory" ? stat.isDirectory() : stat.isFile();
    if (!matches || realpathSync(target) !== join(realpathSync(home), path)) {
      throw new Error(`Unexpected ${owner} retirement target: ${target}`);
    }
    paths.push(target);
  }
  return paths;
}

export function pendingRetirements(): string[] {
  return retiredPaths(JSON.parse(readFileSync(manifest, "utf8")), process.env.MACHINE_HOME ?? homedir());
}
