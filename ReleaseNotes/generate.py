"""Shared by nh previews and the read-only Caronte tag job."""
import json
import os
import re
import subprocess
from pathlib import Path
from uuid import uuid4

REPO = "neural-harmonics/caronte"
TAG = re.compile(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-beta\.([1-9]\d*))?")
SUBJECT = re.compile(r"(\w+)(?:\(([^)]+)\))?(!?):\s+(.+)")
GROUPS = {"feat": "New features", "perf": "Improvements", "refactor": "Improvements", "fix": "Fixes"}


def baseline(tag, releases):
    def order(name):
        major, minor, patch, beta = TAG.fullmatch(name).groups()
        return int(major), int(minor), int(patch), beta is None, int(beta or 0)

    candidates = [r["tag_name"] for r in releases if not r["draft"] and TAG.fullmatch(r["tag_name"])
                  and not r["tag_name"].startswith("v0.0.0-beta.")
                  and ("-beta." in tag or not (r["prerelease"] or "-beta." in r["tag_name"]))
                  and order(r["tag_name"]) < order(tag)]
    return max(candidates, key=order, default=None)


def summarize(subjects):
    sections = {name: [] for name in ("Breaking changes", "New features", "Improvements", "Fixes")}
    seen = set()
    for subject in subjects:
        match = SUBJECT.fullmatch(subject)
        if not match:
            continue
        kind, scope, breaking, text = match.groups()
        if scope in {"ci", "deployment", "release", "test", "tests", "identity", "deps", "build"}:
            continue
        group = "Breaking changes" if breaking else GROUPS.get(kind)
        text = re.sub(r"\s+\(#\d+\)$", "", text).strip()
        if not group or not text or text.casefold() in seen:
            continue
        seen.add(text.casefold())
        text = re.sub(r"([\\`*_<>\[\]])", r"\\\1", text).replace("@", "@\u200b")
        sections[group].append("- " + text[0].upper() + text[1:])
    return "\n\n".join("## " + title + "\n\n" + "\n".join(items)
                        for title, items in sections.items() if items)


def render(path, sha, tag, unsigned, releases):
    if not TAG.fullmatch(tag):
        raise ValueError("Invalid release tag")

    def git(*args):
        return subprocess.check_output(["git", *args], cwd=path, text=True).strip()

    previous = baseline(tag, releases)
    override = f"ReleaseNotes/{tag}.md"
    if git("ls-tree", "--name-only", sha, "--", override):
        body = git("show", f"{sha}:{override}")
    elif previous:
        ref = f"refs/tags/{previous}"
        git("merge-base", "--is-ancestor", ref, sha)
        subjects = git("log", "--no-merges", "--format=%s", f"{ref}..{sha}").splitlines()
        body = summarize(subjects) or "No user-facing changes were listed for this build."
    else:
        body = git("show", f"{sha}:ReleaseNotes/first.md")
    if not body:
        raise ValueError("Empty Caronte release notes")
    install = ("Extract the ZIP and move Caronte to Applications.\n\n"
               "**Unsigned beta.** This ad hoc build has no Developer ID signature or notarization. "
               "macOS may block launch. Select the Beta channel in Updates to receive Sparkle updates." if unsigned else
               "Open the DMG and drag Caronte to Applications.")
    parts = [body]
    if previous:
        parts.append(f"[Full changelog](https://github.com/{REPO}/compare/{previous}...{tag})")
    parts += ["## Installation", install, "Requires macOS 14 or later on Apple silicon.",
              "## Build information",
              f"{tag} · {'Beta' if '-beta.' in tag else 'Stable'} · Release · arm64 · `{sha[:12]}`\n\n"
              "Verify the download with `shasum -a 256 -c SHA256SUMS` in the folder containing both files."]
    notes = "\n\n".join(parts)
    if len(notes.encode()) > 50000:
        raise ValueError(f"Shorten the changelog with {override}")
    return notes


def generate(path, sha, tag, unsigned):
    pages = json.loads(subprocess.check_output(
        ["gh", "api", "--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100"]))
    return render(path, sha, tag, unsigned, [r for page in pages for r in page])


if __name__ == "__main__":
    tag = os.environ["GITHUB_REF_NAME"]
    notes = generate(Path.cwd(), os.environ["GITHUB_SHA"], tag,
                     "-beta." in tag and os.environ.get("UNSIGNED_TAG") == tag)
    marker = uuid4().hex
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"notes<<{marker}\n{notes}\n{marker}", file=output)
