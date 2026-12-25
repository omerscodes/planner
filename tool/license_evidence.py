#!/usr/bin/env python3
"""Collect exact-version licensing evidence without executing dependency code.

Run after flutter pub get --enforce-lockfile and plannerLicenseInventory.
This is an evidence collector, not an automatic legal decision.
"""
import hashlib
import io
import json
import pathlib
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET
import zipfile

LEGAL = re.compile(r"^(?:licen[cs]es?|notice[s]?|copying|copyright|third[_ .-]?party[_ .-]?(?:notice[s]?|licen[cs]es?)|AL2\.0|LGPL2\.1)(?:[._-].*)?$", re.I)
MAX_TEXT = 8 * 1024 * 1024


def digest(data):
    return hashlib.sha256(data).hexdigest()


def legal_name(name):
    return bool(LEGAL.fullmatch(pathlib.PurePosixPath(name).name))


def text_bytes(raw):
    if len(raw) > MAX_TEXT:
        raise ValueError("Oversized legal text")
    for enc in ("utf-8-sig", "utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else ("utf-8-sig",):
        try:
            text = raw.decode(enc)
            if "\x00" not in text:
                return text
        except UnicodeError:
            pass
    raise ValueError("Not readable legal text")


def documents_from_zip(path):
    docs = []
    def unpack(z, prefix="", depth=0):
        for item in sorted(z.infolist(), key=lambda x: x.filename):
            if item.is_dir():
                continue
            name = item.filename
            if legal_name(name):
                raw = z.read(item)
                try:
                    txt = text_bytes(raw)
                except ValueError:
                    # Non-text notices need explicit review rather than guessing.
                    docs.append({"path": prefix + name, "sha256": digest(raw),
                                 "unreadable": True})
                else:
                    docs.append({"path": prefix + name, "sha256": digest(raw), "text": txt})
            elif depth == 0 and name.endswith(".jar"):
                with zipfile.ZipFile(io.BytesIO(z.read(item))) as nested:
                    unpack(nested, prefix + name + "!/", depth + 1)
    with zipfile.ZipFile(path) as z:
        unpack(z)
    return docs


def pom_metadata(path):
    raw = pathlib.Path(path).read_bytes()
    root = ET.fromstring(raw)
    def field(elem, key):
        return elem.findtext("{*}" + key, default="").strip()
    return {"sha256": digest(raw), "description": field(root, "description"),
            "url": field(root, "url"),
            "licenses": [{key: field(el, key) for key in ("name", "url", "distribution")}
                         for el in root.findall("{*}licenses/{*}license")],
            "parent": ({key: field(root.find("{*}parent"), key)
                        for key in ("groupId", "artifactId", "version")}
                       if root.find("{*}parent") is not None else None)}


def pub_evidence(app, graph):
    conf = app / ".dart_tool/package_config.json"
    cfg = json.loads(conf.read_text())
    roots = {p["name"]: pathlib.Path(urllib.parse.unquote(urllib.parse.urlparse(
        urllib.parse.urljoin(conf.as_uri(), p["rootUri"])).path))
             for p in cfg["packages"]}
    result = []
    for row in sorted(graph["packages"], key=lambda x: x["name"]):
        if row["name"] == graph["root"]:
            continue
        root = roots[row["name"]]
        docs = []
        for p in sorted(root.iterdir()):
            if p.is_file() and legal_name(p.name):
                raw = p.read_bytes()
                docs.append({"path": p.name, "sha256": digest(raw), "text": text_bytes(raw)})
        result.append({"name": row["name"], "version": row["version"],
                       "kind": row.get("kind"), "source": row.get("source"),
                       "dependencies": row.get("dependencies", []), "documents": docs})
    return result


def collect(app, out):
    graph = json.loads((out / "maven-files.json").read_text())
    rows = []
    for row in graph["modules"]:
        artifacts = []
        for kind in ("binaries", "sources"):
            for file in sorted(set(row[kind])):
                path = pathlib.Path(file)
                raw = path.read_bytes()
                # Metadata-only modules may not produce a binary archive.
                docs = documents_from_zip(path) if zipfile.is_zipfile(path) else []
                artifacts.append({"kind": kind, "file": path.name,
                                  "sha256": digest(raw), "documents": docs})
        rows.append({"name": row["name"], "version": row["version"],
                     "poms": [pom_metadata(x) for x in row["poms"]],
                     "artifacts": artifacts})
    pubgraph = json.loads((out / "pub-graph.json").read_text())
    pub = pub_evidence(app, pubgraph)
    flutter = pathlib.Path(json.loads((out / "flutter-version.json").read_text())["flutterRoot"])
    font_root = flutter / "bin/cache/artifacts/material_fonts"
    font_docs = []
    if font_root.exists():
        for p in sorted(font_root.rglob("*")):
            if p.is_file() and legal_name(p.name):
                raw = p.read_bytes()
                font_docs.append({"path": p.relative_to(font_root).as_posix(),
                                  "sha256": digest(raw), "text": text_bytes(raw)})
    result = {"maven": rows, "mavenEdges": graph["edges"], "pub": pub,
              "materialFontDocuments": font_docs}
    (out / "license-evidence.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(f"Collected {len(pub)} Pub/SDK records and {len(rows)} Maven module records")
    for row in rows:
        print(row["name"], row["version"], "POM licenses:",
              [d["name"] for p in row["poms"] for d in p["licenses"]],
              "license files:", sum(len(a["documents"]) for a in row["artifacts"]))
    for name in ("settings.gradle.kts", "settings.gradle", "gradle/wrapper/gradle-wrapper.properties", "app/build.gradle.kts", "app/build.gradle"):
        source = app / "android" / name
        if source.exists():
            (out / name.replace("/", "-")).write_bytes(source.read_bytes())


if __name__ == "__main__":
    collect(pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve())
