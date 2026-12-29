"""Capture and recreate Safari web apps using the native Add to Dock workflow."""

import argparse
import json
import plistlib
import subprocess
from pathlib import Path
from urllib.parse import urlsplit

MANIFEST = Path(__file__).resolve().parents[1] / "config/safari-web-apps.json"
APPLICATIONS = Path.home() / "Applications"


def start_url(raw):
    parts = urlsplit(raw)
    if parts.scheme != "https" or not parts.hostname or parts.username or parts.password:
        raise ValueError("Expected a public HTTPS URL without credentials")
    # Never carry query parameters or fragments from a signed-in session.
    return parts._replace(query="", fragment="").geturl()


def installed():
    for app in sorted(APPLICATIONS.glob("*.app")):
        info = app / "Contents/Info.plist"
        if not info.is_file():
            continue
        with info.open("rb") as stream:
            bundle = plistlib.load(stream)
        if not bundle.get("CFBundleIdentifier", "").startswith("com.apple.Safari.WebApp."):
            continue
        url = bundle.get("Manifest", {}).get("start_url")
        if not url:
            raise ValueError(f"{app.name} has no Safari start URL")
        yield {"name": app.stem, "url": start_url(url)}


def capture():
    apps = list(installed())
    print("Review the names and URLs before saving. Exclude private links or account-specific paths.")
    for app in apps:
        print(f"  {app['name']}  {app['url']}")
    if not apps or input("Save these Safari web apps to the repo? Type yes: ") != "yes":
        return
    MANIFEST.write_text(json.dumps(apps, indent=2, ensure_ascii=False) + "\n")


def missing(apps):
    existing = {app["name"]: app["url"] for app in installed()}
    for app in apps:
        name, url = app["name"], app["url"]
        if not name or Path(name).name != name or start_url(url) != url:
            raise ValueError("Invalid Safari web app recipe")
        if name not in existing:
            yield app
        elif existing[name] != url:
            raise ValueError(f"{name} already exists with a different start URL. Review it in Safari.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["capture", "check", "apply"])
    mode = parser.parse_args().mode
    if mode == "capture":
        return capture()
    apps = json.loads(MANIFEST.read_text())
    for app in list(missing(apps)):
        name = app["name"]
        print(f"[DIFF] safari.web-app.{name}: missing")
        if mode == "check":
            continue
        if not list(missing([app])):
            continue
        if input(f"Open {name} in Safari to create it? [y/N] ").lower() != "y":
            continue
        subprocess.run(["/usr/bin/open", "-a", "Safari", app["url"]], check=True)
        print(f'In Safari, choose File > Add to Dock, name it "{name}", then click Add.')
        input("Press Enter after adding the app: ")
        if list(missing([app])):
            print(f"[PENDING] {name} is still missing. Rerun the recipe to retry.")
        else:
            print(f"Verified {name}.")


if __name__ == "__main__":
    main()
