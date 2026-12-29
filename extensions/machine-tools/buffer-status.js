"use strict";

const fs = require("node:fs");
const path = require("node:path");
const { randomUUID } = require("node:crypto");

const defaultDirectory = () => `/tmp/machine-tools-buffers-${process.getuid()}`;
const hostPattern = /^host-(\d+)-[a-f\d-]{36}$/;
const requestPattern = /^check-[a-f\d-]{36}$/;

function privateDirectory(directory) {
  try {
    fs.mkdirSync(directory, { mode: 0o700 });
  } catch (error) {
    if (error.code !== "EEXIST") throw error;
  }
  const stat = fs.lstatSync(directory);
  if (!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & 0o077)) {
    throw new Error("Buffer status directory is not private.");
  }
}

function canonical(file) {
  try {
    return fs.realpathSync.native(file);
  } catch {
    return path.resolve(file);
  }
}

function documentStatus(documents, file) {
  const target = canonical(file);
  const matches = documents.filter(doc =>
    doc.uri.scheme === "file"
    && canonical(doc.uri.fsPath) === target
  );
  if (matches.some(doc => doc.isDirty)) return "dirty";
  return matches.length ? "clean" : "not-open";
}

function serveBufferStatus(documents, directory = defaultDirectory()) {
  privateDirectory(directory);
  const host = `host-${process.pid}-${randomUUID()}`;
  const registration = path.join(directory, host);
  const removeRegistration = () => {
    try {
      fs.unlinkSync(registration);
    } catch {}
  };
  function replyTo(name) {
    try {
      const request = path.join(directory, name);
      const reply = path.join(request, host);
      if (fs.existsSync(reply)) return;
      const target = fs.readFileSync(path.join(request, "path"), "utf8");
      if (!path.isAbsolute(target)) return;
      const temporary = `${reply}.tmp`;
      fs.writeFileSync(temporary, documentStatus(documents(), target), { mode: 0o600 });
      fs.renameSync(temporary, reply);
    } catch {
      // A vanished request or failed read yields no reply, never a clean result.
    }
  }
  // FSEvents can coalesce request-directory renames. Poll only this private
  // directory; don't inspect documents unless a request is waiting.
  const timer = setInterval(() => {
    let names;
    try {
      names = fs.readdirSync(directory);
    } catch {
      return;
    }
    names.filter(name => requestPattern.test(name)).forEach(replyTo);
  }, 200);
  timer.unref();
  const dispose = () => {
    clearInterval(timer);
    removeRegistration();
  };
  try {
    fs.writeFileSync(registration, "", { mode: 0o600, flag: "wx" });
  } catch (error) {
    dispose();
    throw error;
  }
  return { dispose };
}

function activeHosts(directory) {
  return fs.readdirSync(directory).filter(name => {
    const match = hostPattern.exec(name);
    if (!match) return false;
    try {
      process.kill(Number(match[1]), 0);
    } catch (error) {
      if (error.code === "ESRCH") return false;
    }
    return true;
  }).sort();
}

async function queryBufferStatus(file, directory = defaultDirectory(), timeout = 1500) {
  privateDirectory(directory);
  const target = canonical(file);
  const hosts = activeHosts(directory);
  if (!hosts.length) return "unknown";
  const id = randomUUID();
  const pending = path.join(directory, `pending-${id}`);
  const request = path.join(directory, `check-${id}`);
  try {
    fs.mkdirSync(pending, { mode: 0o700 });
    fs.writeFileSync(path.join(pending, "path"), target, { mode: 0o600 });
    fs.renameSync(pending, request);
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      const statuses = hosts.map(host => {
        try {
          return fs.readFileSync(path.join(request, host), "utf8");
        } catch (error) {
          if (error.code === "ENOENT") return undefined;
          throw error;
        }
      });
      if (statuses.includes("dirty")) return "dirty";
      const complete = statuses.every(status => status === "clean" || status === "not-open");
      if (complete) {
        const unchanged = JSON.stringify(hosts) === JSON.stringify(activeHosts(directory));
        return unchanged && statuses.includes("clean") ? "clean" : "unknown";
      }
      await new Promise(resolve => setTimeout(resolve, 25));
    }
    return "unknown";
  } finally {
    fs.rmSync(pending, { recursive: true, force: true });
    fs.rmSync(request, { recursive: true, force: true });
  }
}

if (require.main === module) {
  const files = process.argv.slice(2);
  if (!files.length) {
    console.error("Usage: node buffer-status.js <file>…");
    process.exitCode = 2;
  } else {
    Promise.all(files.map(async file => {
      const status = await queryBufferStatus(file).catch(() => "unknown");
      return { file: path.resolve(file), status };
    })).then(results => {
      console.log(JSON.stringify(results));
      process.exitCode = results.some(result => result.status === "dirty")
        ? 1
        : results.every(result => result.status === "clean")
        ? 0
        : 2;
    });
  }
}

module.exports = { documentStatus, serveBufferStatus, queryBufferStatus };
