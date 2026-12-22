#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# watch.py OUT: what baul should look at, as Markdown in OUT (empty when there is nothing):
#   - an input of versions.toml with a newer release upstream;
#   - a musl commit after the pinned release that reads like a security fix and is not pinned yet;
#   - a CVE that the NVD database matches against the pinned version of a component that ends up
#     inside the programs (musl, mingw-w64, wasi-libc) or builds them (LLVM: clang, lld, compiler-rt),
#     published after that version and, when NVD gives version ranges, not only for older versions:
#     an older one is known, and NVD matches old ones loosely. Without the date of the pinned release
#     a component's CVEs are not checked, and "Checks that failed" says so. LLVM is
#     three versions: ours, and those llvm-mingw and wasi-sdk built their compiler-rt with. musl's
#     findings concern wasi-libc too, which carries musl's code.
# It does not look at the C libraries Maola downloads, nor at libSystem, which macOS updates.
# Only the standard library: it runs on any runner. GITHUB_TOKEN, when set, raises GitHub's limits.

import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1]


def toml(path):
    """The string values of a flat toml file: {section: {key: value}}."""
    data, section = {}, None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if m := re.fullmatch(r"\[([^\]]+)\]", line):
                section = data.setdefault(m.group(1), {})
            elif section is not None and (m := re.fullmatch(r'(\w+)\s*=\s*"(.*)"', line)):
                section[m.group(1)] = m.group(2)
    return data


def get(url, accept="application/json", github=False):
    headers = {"User-Agent": "baul-watch", "Accept": accept}
    if github and os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["GITHUB_TOKEN"]
    for attempt in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as r:
                return r.read().decode("utf-8")
        except Exception as e:  # a flaky service must not hide the rest of the report
            error = e
            time.sleep(5 * (attempt + 1))
    raise RuntimeError(f"{url}: {error}")


def github(path):
    return json.loads(get("https://api.github.com/" + path, "application/vnd.github+json", github=True))


def version_key(text):
    return [int(n) for n in re.findall(r"\d+", text)]


def released(url):
    """When the file at URL was published: the day of its Last-Modified."""
    request = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "baul-watch"})
    with urllib.request.urlopen(request, timeout=60) as r:
        return time.strftime("%Y-%m-%d", time.strptime(r.headers["Last-Modified"], "%a, %d %b %Y %H:%M:%S GMT"))


def published(repo, tag):
    return github(f"repos/{repo}/releases/tags/{tag}")["published_at"][:10]


versions = toml(os.path.join(ROOT, "versions.toml"))
updates, fixes, cves, errors = [], [], [], []


def check(name, pinned, latest, link):
    if version_key(latest) > version_key(pinned):
        updates.append(f"| {name} | {pinned} | [{latest}]({link}) |")


# Newer releases of the inputs.
# LLVM: a newer release is of use only with a binary for every host of versions.toml (the file
# name of each pinned url, with the new version); one without is listed with what it lacks. A new
# major means the pinned one gets no more fixes: LLVM fixes only its latest major.
try:
    pinned = versions["llvm"]["version"]
    hosts = {name.removeprefix("host."): os.path.basename(entry["url"])
             for name, entry in versions.items() if name.startswith("host.")}
    releases = github("repos/llvm/llvm-project/releases?per_page=30")
    for release in sorted(releases, key=lambda r: version_key(r["tag_name"]), reverse=True):
        tag = release["tag_name"]
        if release["prerelease"] or release["draft"] or not re.fullmatch(r"llvmorg-\d+\.\d+\.\d+", tag):
            continue
        latest = tag.removeprefix("llvmorg-")
        if version_key(latest) <= version_key(pinned):
            continue
        assets = {a["name"] for a in release["assets"]}
        missing = [h for h, f in sorted(hosts.items()) if f.replace(pinned, latest) not in assets]
        link = f"https://github.com/llvm/llvm-project/releases/tag/{tag}"
        note = f", a new major: LLVM {version_key(pinned)[0]} gets no more fixes" \
            if version_key(latest)[0] > version_key(pinned)[0] else ""
        if missing:
            updates.append(f"| LLVM | {pinned} | [{latest}]({link}){note}, not usable: no binary for {', '.join(missing)} |")
        else:
            updates.append(f"| LLVM | {pinned} | [{latest}]({link}){note} |")
            break  # the newest usable one: the older ones are of no more use
except Exception as e:
    errors.append(f"LLVM: {e}")
try:
    tag = github("repos/mstorsjo/llvm-mingw/releases/latest")["tag_name"]
    check("llvm-mingw", versions["llvm-mingw"]["version"], tag, f"https://github.com/mstorsjo/llvm-mingw/releases/tag/{tag}")
except Exception as e:
    errors.append(f"llvm-mingw: {e}")
try:
    tag = github("repos/WebAssembly/wasi-sdk/releases/latest")["tag_name"]
    check("wasi-sdk", versions["wasi-sdk"]["version"], tag.removeprefix("wasi-sdk-") + ".0",
          f"https://github.com/WebAssembly/wasi-sdk/releases/tag/{tag}")
except Exception as e:
    errors.append(f"wasi-sdk: {e}")
try:
    head = github("repos/tinygo-org/macos-minimal-sdk/commits/main")
    pinned = versions["macos-minimal-sdk"]["version"]
    if head["sha"] != pinned:
        updates.append(f"| macos-minimal-sdk | {pinned[:12]} | [{head['sha'][:12]}]"
                       f"(https://github.com/tinygo-org/macos-minimal-sdk/compare/{pinned}...{head['sha']}) |")
except Exception as e:
    errors.append(f"macos-minimal-sdk: {e}")
try:
    releases = re.findall(r"musl-(\d+\.\d+\.\d+)\.tar\.gz", get("https://musl.libc.org/releases.html", "text/html"))
    latest = max(releases, key=version_key)
    check("musl", versions["musl"]["version"], latest, "https://musl.libc.org/releases.html")
except Exception as e:
    errors.append(f"musl releases: {e}")

# musl commits that read like security fixes, not pinned yet (the last commits of master).
SECURITY = re.compile(r"CVE-\d{4}-\d+|security|overflow|out[- ]of[- ]bounds|memory corruption|use[- ]after[- ]free", re.I)
try:
    musl_date = released(versions["musl"]["url"])
    pinned = {pin.split(":")[0] for pin in versions["musl"].get("patches", "").split()}
    ns = {"a": "http://www.w3.org/2005/Atom"}
    feed = ET.fromstring(get("https://git.musl-libc.org/cgit/musl/atom/?h=master", "application/atom+xml"))
    for entry in feed.findall("a:entry", ns):
        commit = entry.findtext("a:id", "", ns).strip()
        title = entry.findtext("a:title", "", ns).strip()
        body = entry.findtext("a:content", "", ns)
        date = entry.findtext("a:updated", "", ns)[:10]
        if commit in pinned or date < musl_date or not SECURITY.search(title + "\n" + body):
            continue
        cve = " ".join(sorted(set(re.findall(r"CVE-\d{4}-\d+", title + body))))
        fixes.append(f"| {date} | [{commit[:12]}](https://git.musl-libc.org/cgit/musl/commit/?id={commit}) | "
                     f"{title.replace('|', '/')} | {cve} |")
except Exception as e:
    errors.append(f"musl commits: {e}")

# The LLVM of llvm-mingw, as its build script says, must be the one versions.toml pins.
try:
    script = get(f"https://api.github.com/repos/mstorsjo/llvm-mingw/contents/build-llvm.sh?ref={versions['llvm-mingw']['version']}",
                 "application/vnd.github.raw", github=True)
    built_with = re.search(r"LLVM_VERSION:=llvmorg-([\d.]+)", script).group(1)
    if built_with != versions["llvm-mingw"]["llvm_version"]:
        errors.append(f"llvm-mingw {versions['llvm-mingw']['version']} was built with LLVM {built_with}, "
                      f"versions.toml says {versions['llvm-mingw']['llvm_version']}")
except Exception as e:
    errors.append(f"LLVM of llvm-mingw: {e}")

# CVEs of the pinned versions, from NVD (5 requests in 30 s without a key: one every 7 s).
# The mingw-w64 of llvm-mingw, as its build script says, must be the commit versions.toml pins, and
# that commit must follow the pinned release of mingw-w64 and no newer one: NVD knows mingw-w64 by its
# releases.
mingw = versions["llvm-mingw"]
try:
    script = get(f"https://api.github.com/repos/mstorsjo/llvm-mingw/contents/build-mingw-w64.sh?ref={mingw['version']}",
                 "application/vnd.github.raw", github=True)
    built = re.search(r"MINGW_W64_VERSION:=([0-9a-f]{40})", script).group(1)
    if built != mingw["mingw_w64_commit"]:
        errors.append(f"llvm-mingw {mingw['version']} was built with mingw-w64 {built[:12]}, "
                      f"versions.toml says {mingw['mingw_w64_commit'][:12]}")
    else:
        follows = lambda tag: github(f"repos/mingw-w64/mingw-w64/compare/{tag}...{built}")["status"] in ("ahead", "identical")
        if not follows("v" + mingw["mingw_w64_version"]):
            errors.append(f"mingw-w64 {built[:12]} does not follow v{mingw['mingw_w64_version']}, as versions.toml says")
        newer = [t["name"] for t in github("repos/mingw-w64/mingw-w64/tags?per_page=30")
                 if re.fullmatch(r"v\d+\.\d+\.\d+", t["name"])
                 and version_key(t["name"]) > version_key(mingw["mingw_w64_version"]) and follows(t["name"])]
        if newer:
            errors.append(f"mingw-w64 {built[:12]} follows {max(newer, key=version_key)}, "
                          f"versions.toml says {mingw['mingw_w64_version']}")
except Exception as e:
    errors.append(f"mingw-w64 of llvm-mingw: {e}")


def since(what):
    """The release date WHAT reads, or the error that kept it from being read."""
    try:
        return what(), None
    except Exception as e:
        return None, e


def ends_before(cve, prefix, pinned):
    """Whether every version range NVD gives for the product of PREFIX (cpe:2.3:a:<vendor>:<product>:)
    ends before PINNED: False when NVD gives none, or one that is open or reaches PINNED."""
    ends = []
    for config in cve.get("configurations", []):
        for node in config.get("nodes", []):
            for match in node.get("cpeMatch", []):
                if not match.get("vulnerable") or not match.get("criteria", "").startswith(prefix):
                    continue
                exact = match["criteria"][len(prefix):].split(":")[0]
                if "versionEndExcluding" in match:
                    ends.append(version_key(match["versionEndExcluding"]) <= version_key(pinned))
                elif "versionEndIncluding" in match:
                    ends.append(version_key(match["versionEndIncluding"]) < version_key(pinned))
                elif exact not in ("*", "-", ""):
                    ends.append(version_key(exact) < version_key(pinned))
                else:
                    return False
    return bool(ends) and all(ends)


# (name, query, the cpe prefix and the pinned version for the ranges of NVD, published since): a CVE
# published before the pinned release, or whose ranges all end before the pinned version, is left out;
# so are LLVM's CVEs of parts baul does not carry. Without the release date the CVEs are not checked.
musl = versions["musl"]["version"]
queries = [
    ("musl " + musl + " (and wasi-libc)", "virtualMatchString=cpe:2.3:a:musl-libc:musl:" + musl,
     ("cpe:2.3:a:musl-libc:musl:", musl), since(lambda: released(versions["musl"]["url"]))),
    *[(name, "virtualMatchString=cpe:2.3:a:llvm:llvm:" + version, ("cpe:2.3:a:llvm:llvm:", version), date)
      for name, version, date in [
          ("LLVM " + versions["llvm"]["version"], versions["llvm"]["version"],
           since(lambda: published("llvm/llvm-project", "llvmorg-" + versions["llvm"]["version"]))),
          ("LLVM " + versions["llvm-mingw"]["llvm_version"] + " (compiler-rt of llvm-mingw)", versions["llvm-mingw"]["llvm_version"],
           since(lambda: published("mstorsjo/llvm-mingw", versions["llvm-mingw"]["version"]))),
          ("LLVM " + versions["wasi-sdk"]["llvm_version"] + " (compiler-rt of wasi-sdk)", versions["wasi-sdk"]["llvm_version"],
           since(lambda: published("WebAssembly/wasi-sdk", "wasi-sdk-" + versions["wasi-sdk"]["version"].split(".")[0]))),
      ]],
    # NVD has mingw-w64 under two vendors, mingw-w64 and mingw.
    *[(f"mingw-w64 {mingw['mingw_w64_version']} (master {mingw['mingw_w64_commit'][:12]})",
       f"virtualMatchString=cpe:2.3:a:{vendor}:mingw-w64:" + mingw["mingw_w64_version"],
       (f"cpe:2.3:a:{vendor}:mingw-w64:", mingw["mingw_w64_version"]),
       since(lambda: published("mstorsjo/llvm-mingw", mingw["version"])))
      for vendor in ("mingw-w64", "mingw")],
    ("wasi-libc", "keywordSearch=wasi-libc", None,
     since(lambda: published("WebAssembly/wasi-sdk", "wasi-sdk-" + versions["wasi-sdk"]["version"].split(".")[0]))),
]
NOT_CARRIED = re.compile(r"\b(mlir|flang|lldb|libc\+\+|polly|openmp|bolt|clangd|clang-tidy|llvm-objdump|llvm-readobj)\b", re.I)
for name, query, ranges, (after, error) in queries:
    if after is None:
        errors.append(f"NVD {name}: its CVEs were not checked, the release date could not be read ({error})")
        continue
    try:
        data = json.loads(get("https://services.nvd.nist.gov/rest/json/cves/2.0?" + query + "&resultsPerPage=200"))
        for item in data.get("vulnerabilities", []):
            cve = item["cve"]
            metrics = cve.get("metrics", {})
            score = next((m[0]["cvssData"]["baseScore"] for key in ("cvssMetricV40", "cvssMetricV31", "cvssMetricV30")
                          if (m := metrics.get(key))), "")
            text = next((d["value"] for d in cve.get("descriptions", []) if d["lang"] == "en"), "")
            if cve.get("published", "")[:10] < after or (ranges and ends_before(cve, *ranges)) \
                    or (name.startswith("LLVM") and NOT_CARRIED.search(text)):
                continue
            text = re.sub(r"\s+", " ", text)[:160].replace("|", "/")
            cves.append(f"| {name} | [{cve['id']}](https://nvd.nist.gov/vuln/detail/{cve['id']}) | "
                        f"{cve.get('published', '')[:10]} | {score} | {text} |")
    except Exception as e:
        errors.append(f"NVD {name}: {e}")
    time.sleep(7)

report = []
if updates:
    report += ["## Newer releases", "", "| Input | Pinned | Latest |", "|---|---|---|", *updates, ""]
if fixes:
    report += ["## musl commits that read like security fixes, not pinned (they concern wasi-libc too)",
               "", f"Commits of master after the pinned release ({musl_date}).",
               "", "| Date | Commit | Title | CVE |", "|---|---|---|---|", *fixes, ""]
if cves:
    report += ["## CVEs that NVD matches against the pinned versions", "",
               "Published after the pinned release of each component, and not only for versions before it.", "",
               "| Component | CVE | Published | CVSS | Description |", "|---|---|---|---|---|", *cves, ""]
if errors:
    report += ["## Checks that failed", "", *[f"- {e}" for e in errors], ""]
with open(out, "w", encoding="utf-8", newline="\n") as f:
    if report:
        f.write("What baul's inputs have new upstream, from recipes/watch.py. Each finding asks for a look, "
                "not always for a change: an update is a new pin in versions.toml, and the next green build of "
                "main is its release.\n\n" + "\n".join(report))
print("\n".join(report) or "nothing to report")
