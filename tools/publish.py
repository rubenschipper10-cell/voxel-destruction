#!/usr/bin/env python3
"""Publish a new version of Voxel Destruction.

    python tools/publish.py 0.5.0
    python tools/publish.py 0.5.0 --dry-run
    python tools/publish.py 0.5.0 --notes "Short release text"

The script sets config/version in project.godot (the one version number of the
game), builds the Windows exe, zips it, writes build/version.json with the
version, the file name and the size, then creates a GitHub release on
rubenschipper10-cell/voxel-destruction with the zip, the exe and version.json
attached. The token comes from GH_TOKEN or GITHUB_TOKEN. If neither is set the
script asks for one. Nothing is published without a token.

This script never runs by itself and never pushes to the repository.
"""

import argparse
import getpass
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO = "rubenschipper10-cell/voxel-destruction"
EXE = ROOT / "build" / "windows" / "VoxelDestruction.exe"
ZIP = ROOT / "build"
VERSION_JSON = ROOT / "build" / "version.json"
PROJECT = ROOT / "project.godot"
PRESETS = ROOT / "export_presets.cfg"
EXE_NAME = "VoxelDestruction.exe"


def fail(message):
    print("ERROR: " + message)
    sys.exit(1)


def set_version(version):
    """Writes the version to the one place, and to the exe properties."""
    text = PROJECT.read_text(encoding="utf-8")
    new, count = re.subn(r'(config/version=")[^"]*(")', r"\g<1>%s\g<2>" % version, text, count=1)
    if count != 1:
        fail("could not find config/version in project.godot")
    if new != text:
        PROJECT.write_text(new, encoding="utf-8")
        print("version set to %s in project.godot" % version)

    text = PRESETS.read_text(encoding="utf-8")
    for key in ("application/file_version", "application/product_version"):
        text = re.sub(r'%(key)s="[^"]*"' % {"key": key}, '%s="%s"' % (key, version), text)
    PRESETS.write_text(text, encoding="utf-8")


def godot_binary():
    return os.environ.get("GODOT", "godot")


def build():
    godot = godot_binary()
    EXE.parent.mkdir(parents=True, exist_ok=True)
    for args in (
        ["--headless", "--path", str(ROOT), "--import"],
        ["--headless", "--path", str(ROOT), "--export-release", "Windows Desktop", str(EXE)],
    ):
        print("+ " + " ".join([godot] + args))
        try:
            subprocess.run([godot] + args, cwd=ROOT, check=True)
        except FileNotFoundError:
            fail("Godot was not found. Set the GODOT variable to the Godot 4.8 binary.")
        except subprocess.CalledProcessError as error:
            fail("the Godot step failed with code %d" % error.returncode)
    if not EXE.exists():
        fail("the export made no exe")


def make_zip(version):
    path = ZIP / ("voxel-destruction-v%s-win.zip" % version)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as bundle:
        bundle.write(EXE, EXE_NAME)
    print("zip: %s (%d bytes)" % (path, path.stat().st_size))
    return path


def make_version_json(version):
    data = {
        "version": version,
        "file": EXE_NAME,
        "size": EXE.stat().st_size,
        "zip": "voxel-destruction-v%s-win.zip" % version,
    }
    VERSION_JSON.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print("version.json: %s" % VERSION_JSON)
    return data


def read_token():
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        return token.strip()
    print("No GitHub token in GH_TOKEN or GITHUB_TOKEN.")
    return getpass.getpass("Paste a GitHub token (it needs the repo scope): ").strip()


def api(url, token, payload=None, method="POST", timeout=120):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Authorization": "Bearer " + token,
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "voxel-destruction-publish",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        body = response.read().decode("utf-8")
    return json.loads(body) if body else {}


def upload(upload_url, token, path, name):
    print("upload " + name)
    size = path.stat().st_size
    with path.open("rb") as handle:
        request = urllib.request.Request(
            upload_url,
            data=handle,
            method="POST",
            headers={
                "Authorization": "Bearer " + token,
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "User-Agent": "voxel-destruction-publish",
                "Content-Type": "application/octet-stream",
                "Content-Length": str(size),
            },
        )
        with urllib.request.urlopen(request, timeout=1800) as response:
            return json.loads(response.read().decode("utf-8"))


def publish(version, tag, notes, zip_path):
    token = read_token()
    if not token:
        fail("no token, nothing was published")

    try:
        release = api(
            "https://api.github.com/repos/%s/releases" % REPO,
            token,
            {
                "tag_name": tag,
                "name": tag,
                "body": notes,
                "draft": False,
                "prerelease": False,
            },
        )
    except urllib.error.HTTPError as error:
        text = error.read().decode("utf-8", "replace")
        if error.code == 422:
            fail("release %s already exists: %s" % (tag, text))
        fail("GitHub said %d: %s" % (error.code, text))

    upload_url = release["upload_url"].split("{")[0]
    try:
        upload(upload_url + "?name=" + EXE_NAME, token, EXE, EXE_NAME)
        upload(upload_url + "?name=" + zip_path.name, token, zip_path, zip_path.name)
        upload(upload_url + "?name=version.json", token, VERSION_JSON, "version.json")
    except urllib.error.HTTPError as error:
        fail("the release was made but an upload failed (%d): %s" % (error.code, error.read().decode("utf-8", "replace")))

    print("")
    print("published: " + release["html_url"])


def main():
    parser = argparse.ArgumentParser(description="Build and publish a new version.")
    parser.add_argument("version", help="for example 0.5.0")
    parser.add_argument("--dry-run", action="store_true", help="build the zip and version.json only")
    parser.add_argument("--notes", default="", help="release text")
    args = parser.parse_args()

    version = args.version.strip().lstrip("vV")
    if not re.fullmatch(r"\d+(\.\d+){1,3}", version):
        fail("the version must look like 0.5.0")

    print("version " + version)
    set_version(version)
    build()
    zip_path = make_zip(version)
    make_version_json(version)

    if args.dry_run:
        print("dry run: no release was made")
        return

    tag = "v" + version
    notes = args.notes.strip() or "Voxel Destruction %s. Download VoxelDestruction.exe or the zip." % tag
    publish(version, tag, notes, zip_path)


if __name__ == "__main__":
    main()
