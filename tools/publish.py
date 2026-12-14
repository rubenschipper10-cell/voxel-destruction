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

The release is made as a draft first. Each uploaded asset is checked against
the local file by size and sha256 digest. It then becomes a public prerelease,
so the asset URLs can be downloaded and checked by size, md5 and sha256 while
the old build is still the latest download. Only after those checks pass does
the release become latest. A failed check marks the release prerelease, so the
old latest build stays in place.

This script never runs by itself and never pushes to the repository.
"""

import argparse
import getpass
import hashlib
import json
import os
import re
import subprocess
import sys
import time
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
LATEST_VERSION_URL = "https://github.com/%s/releases/latest/download/version.json" % REPO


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


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def md5_file(path):
    digest = hashlib.md5()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def asset_url(tag, name):
    return "https://github.com/%s/releases/download/%s/%s" % (REPO, tag, name)


def fetch(url, attempts=8, delay=3.0):
    for attempt in range(attempts):
        request = urllib.request.Request(url, headers={"User-Agent": "voxel-destruction-publish"})
        try:
            with urllib.request.urlopen(request, timeout=300) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code == 404 and attempt < attempts - 1:
                time.sleep(delay)
                continue
            fail("could not download %s (%d): %s" % (url, error.code, error.read().decode("utf-8", "replace")))
        except (urllib.error.URLError, TimeoutError) as error:
            if attempt < attempts - 1:
                time.sleep(delay)
                continue
            fail("could not download %s: %s" % (url, error))


def check_public_assets(version, tag, zip_path):
    expected = [
        (EXE_NAME, EXE, b"MZ"),
        (zip_path.name, zip_path, b"PK"),
        ("version.json", VERSION_JSON, None),
    ]
    print("")
    print("public asset check:")
    data_by_name = {}
    for name, path, magic in expected:
        data = fetch(asset_url(tag, name))
        data_by_name[name] = data
        size = len(data)
        got_md5 = hashlib.md5(data).hexdigest()
        got_sha = hashlib.sha256(data).hexdigest()
        ok = (
            size == path.stat().st_size
            and got_md5 == md5_file(path)
            and got_sha == sha256_file(path)
        )
        if magic is not None and not data.startswith(magic):
            ok = False
        print("  %-34s %12d bytes  md5 %s  sha256 %s  %s" % (
            name, size, got_md5, got_sha[:16], "OK" if ok else "FAIL"))
        if not ok:
            fail("the public asset %s does not match the local file" % name)
    info = json.loads(data_by_name["version.json"].decode("utf-8"))
    if str(info.get("version", "")) != version:
        fail("version.json says %s, expected %s" % (info.get("version"), version))
    if int(info.get("size", 0)) != EXE.stat().st_size:
        fail("version.json size %s does not match the exe" % info.get("size"))


def check_latest(version):
    # The /latest redirect can lag a few seconds behind the publish step.
    latest = {}
    for attempt in range(10):
        latest = json.loads(fetch(LATEST_VERSION_URL).decode("utf-8"))
        if str(latest.get("version", "")) == version:
            print("  latest/download/version.json -> %s" % version)
            return
        if attempt < 9:
            time.sleep(2.0)
    fail("latest/download/version.json still says %s, expected %s" % (latest.get("version"), version))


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
                "name": "Voxel Destruction " + tag,
                "body": notes,
                "draft": True,
                "prerelease": False,
                "make_latest": "false",
                "target_commitish": "main",
            },
        )
    except urllib.error.HTTPError as error:
        text = error.read().decode("utf-8", "replace")
        if error.code == 422:
            fail("release %s already exists: %s" % (tag, text))
        fail("GitHub said %d: %s" % (error.code, text))

    release_id = int(release["id"])
    upload_url = release["upload_url"].split("{")[0]
    files = [(EXE_NAME, EXE), (zip_path.name, zip_path), ("version.json", VERSION_JSON)]
    assets = []
    try:
        for name, path in files:
            assets.append(upload(upload_url + "?name=" + name, token, path, name))
    except urllib.error.HTTPError as error:
        fail("the draft release %s was made but an upload failed (%d): %s" % (
            tag, error.code, error.read().decode("utf-8", "replace")))

    # This is the rule that v0.12.1 needed: check the stored bytes before the
    # release can become the latest download.
    for (name, path), asset in zip(files, assets):
        want_size = path.stat().st_size
        got_size = int(asset.get("size", -1))
        digest = str(asset.get("digest") or "")
        if got_size != want_size:
            fail("asset %s is %d bytes, expected %d; the release stays a draft" % (name, got_size, want_size))
        if not digest:
            asset = api(
                "https://api.github.com/repos/%s/releases/assets/%d" % (REPO, int(asset["id"])),
                token,
                method="GET",
            )
            digest = str(asset.get("digest") or "")
        if digest:
            want_digest = "sha256:" + sha256_file(path)
            if digest != want_digest:
                fail("asset %s digest does not match; the release stays a draft" % name)
            print("stored %s: %d bytes, digest %s" % (name, got_size, digest))
        else:
            # The public sha256 check below is the gate; the metadata digest is
            # an extra check when GitHub reports it.
            print("stored %s: %d bytes, no digest reported" % (name, got_size))

    try:
        # Make it public as a prerelease first, so the heavy public download
        # check runs while the old build is still the latest download.
        api(
            "https://api.github.com/repos/%s/releases/%d" % (REPO, release_id),
            token,
            {"draft": False, "prerelease": True, "make_latest": "false"},
            method="PATCH",
        )
        check_public_assets(version, tag, zip_path)
        # The public bytes match the local files. Only now can it be latest.
        published = api(
            "https://api.github.com/repos/%s/releases/%d" % (REPO, release_id),
            token,
            {"prerelease": False, "make_latest": "true"},
            method="PATCH",
        )
        check_latest(version)
    except BaseException:
        # Any failure after the release became public must take it out of
        # latest at once, so the old build stays the one players get.
        try:
            api(
                "https://api.github.com/repos/%s/releases/%d" % (REPO, release_id),
                token,
                {"prerelease": True, "make_latest": "false"},
                method="PATCH",
            )
            print("marked the release prerelease; latest is not this build")
        except Exception as error:
            print("could not mark the release prerelease: %s" % error)
        raise

    print("")
    print("published: " + published["html_url"])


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
        print("dry run: exe %d bytes, zip %d bytes, no release was made" % (
            EXE.stat().st_size, zip_path.stat().st_size))
        return

    tag = "v" + version
    notes = args.notes.strip() or "Voxel Destruction %s. Download VoxelDestruction.exe or the zip." % tag
    publish(version, tag, notes, zip_path)


if __name__ == "__main__":
    main()
