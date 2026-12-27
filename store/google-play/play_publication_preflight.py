#!/usr/bin/env python3
"""Fail closed on incomplete public-policy/identity materials before Play signing.

This is an offline structural check, not approval of legal claims, the hosted
page, the Play Console forms, the owner, or store policy compliance.
"""
import argparse
import ast
from html.parser import HTMLParser
from pathlib import Path
import re
import sys
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
DRAFT_MARKERS = (
    "owner to confirm", "owner to provide", "owner to publish",
    "owner to approve", "add your email address here", "draft for owner review",
    "draft — do not publish", "draft - do not publish", "privacy policy (draft)",
    "remove this draft notice", "developer must confirm the handling",
    "support data handling — owner to confirm", "the planner authors",
)
RESERVED_HOSTS = ("example.com", "example.org", "example.net", "localhost")
RESERVED_SUFFIXES = (".example", ".invalid", ".localhost", ".local", ".test")


def normalized(text):
    return " ".join(text.split()).casefold()


def draft_markers(text):
    plain = normalized(text)
    return any(marker in plain for marker in DRAFT_MARKERS)


def real_identity(value):
    return bool(value and not draft_markers(value) and not value.startswith(("[", "<"))
                and normalized(value) not in {"tbd", "todo", "placeholder", "unknown", "n/a", "none"}
                and any(ch.isalnum() for ch in value))


def public_host(host):
    if not host or len(host) > 253:
        return False
    host = host.rstrip(".").casefold()
    if ("." not in host or host.endswith(RESERVED_SUFFIXES)
            or any(host == domain or host.endswith("." + domain) for domain in RESERVED_HOSTS)):
        return False
    labels = host.split(".")
    return bool(re.fullmatch(r"[a-z][a-z0-9-]{1,62}", labels[-1])
                and all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", lab)
                        for lab in labels))


def email_valid(value):
    if not value or len(value) > 254 or not re.fullmatch(
        r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[A-Za-z0-9.-]+", value
    ):
        return False
    local, host = value.rsplit("@", 1)
    return (not local.startswith(".") and not local.endswith(".")
            and ".." not in local and public_host(host))


def url_valid(value):
    # Project release gate: require a stable public HTTPS URL, not a private
    # network, placeholder, credential-bearing link, or obvious draft PDF.
    # DNS, HTTP accessibility and policy correctness still need human review.
    if not value or any(ch.isspace() or ord(ch) < 32 for ch in value):
        return False
    try:
        url = urlsplit(value)
        return (url.scheme == "https" and public_host(url.hostname)
                and url.username is None and url.password is None
                and url.port in (None, 443)
                and not unquote(url.path).lower().endswith(".pdf")
                and not url.query and not url.fragment)
    except ValueError:
        return False


def field(listing, name):
    values = []
    for line in listing.splitlines():
        cells = line.strip().split("|")
        if len(cells) == 4 and cells[1].strip() == name:
            values.append(cells[2].strip())
    if len(values) != 1:
        return None
    return values[0].removeprefix("**").removesuffix("**").strip()


def dart_const(text, name):
    pattern = r'''(?m)^\s*const\s+''' + re.escape(name) + r'''\s*=\s*("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')\s*;'''
    matches = re.findall(pattern, text)
    if len(matches) != 1:
        return None
    try:
        value = ast.literal_eval(matches[0])
    except (ValueError, SyntaxError):
        return None
    if not isinstance(value, str) or "$" in value:
        return None
    return value.strip()


class PolicyText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []
        self.hidden = 0

    def handle_starttag(self, tag, attrs):
        if tag in ("style", "script"):
            self.hidden += 1

    def handle_endtag(self, tag):
        if tag in ("style", "script") and self.hidden:
            self.hidden -= 1

    def handle_data(self, data):
        if not self.hidden:
            self.parts.append(data)


def contains_email(policy, address):
    # Reject an apparent match embedded in a different email address.
    email_chars = r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~@-]"
    return bool(re.search(r"(?<!" + email_chars + r")" + re.escape(address)
                          + r"(?![A-Za-z0-9-]|\.[A-Za-z0-9])", policy, flags=re.I))


def preflight(root):
    errors = []
    paths = {
        "listing": root / "store/LISTING.md",
        "markdown": root / "store/PRIVACY_POLICY.md",
        "html": root / "store/google-play/privacy-policy.html",
        "dart": root / "lib/legal.dart",
        "license": root / "LICENSE",
    }
    docs = {}
    for key, path in paths.items():
        try:
            docs[key] = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            errors.append(f"Missing/unreadable {path.relative_to(root)}")
    if errors:
        return errors

    developer = field(docs["listing"], "Developer name")
    support = field(docs["listing"], "Support email")
    policy_url = field(docs["listing"], "Privacy-policy URL")
    holder = dart_const(docs["dart"], "copyrightHolder")
    app_contact = dart_const(docs["dart"], "privacyContact")
    developer_ok = real_identity(developer)
    if not developer_ok:
        errors.append("Approve a real Developer name in store/LISTING.md.")
    if not email_valid(support):
        errors.append("Enter a valid public Support email in store/LISTING.md.")
    if not url_valid(policy_url):
        errors.append("Enter the stable public HTTPS Privacy-policy URL in store/LISTING.md (not a PDF, private link or draft).")
    if not email_valid(app_contact) or app_contact != support:
        errors.append("lib/legal.dart privacyContact must match the approved public support email.")
    if not real_identity(holder) or normalized(holder) not in normalized(docs["license"]):
        errors.append("Approve the copyright holder and match lib/legal.dart to LICENSE.")

    parser = PolicyText()
    parser.feed(docs["html"])
    for label, policy in [("store/PRIVACY_POLICY.md", docs["markdown"]),
                          ("store/google-play/privacy-policy.html", " ".join(parser.parts))]:
        p = normalized(policy)
        if draft_markers(policy):
            errors.append(f"{label} still contains draft or owner placeholders.")
        if developer_ok and normalized(developer) not in p:
            errors.append(f"{label} does not identify the approved developer.")
        if email_valid(support) and not contains_email(p, support):
            errors.append(f"{label} does not contain the approved public support email.")
        if "privacy policy" not in p or "planner" not in p:
            errors.append(f"{label} must identify Planner and clearly label the privacy policy.")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    errors = preflight(args.root.resolve())
    if errors:
        print("BLOCKED: public policy/identity materials are incomplete.", file=sys.stderr)
        for error in errors:
            print("- " + error, file=sys.stderr)
        return 1
    print("PASS: local publication materials are structurally consistent.")
    print("Owner still must confirm identity, public URL access, support handling, declarations and Play approvals.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
