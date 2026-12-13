"""Check tracked release sources for common credential and personal-data leaks.

Reports only paths and rule names, never the matched values. This checks the
current tree, not previously published Git history or ignored local backups.
"""
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
paths = subprocess.check_output(
    ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=root
).decode().split("\0")
forbidden_suffixes = {
    ".p12", ".p8", ".pem", ".key", ".cer", ".der", ".mobileprovision",
    ".ipa", ".xcuserstate", ".log",
}
forbidden_directories = {
    "build", "DerivedData", "xcuserdata", "private", "exports", "diagnostics",
    "backups", ".build", ".swiftpm",
}
rules = {
    "private key": re.compile(rb"-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----"),
    "GitHub token": re.compile(rb"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})\b"),
    "API credential": re.compile(rb"\b(?:sk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}|AKIA[A-Z0-9]{16}|AIza[A-Za-z0-9_-]{30,})\b"),
    "personal home path": re.compile(("/" + "Users" + r"/[^/\s]+/").encode()),
}
email_pattern = re.compile(rb"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
issues = []
for name in sorted(set(paths) - {""}):
    path = Path(name)
    if (path.suffix.lower() in forbidden_suffixes
            or any(part in forbidden_directories or part.endswith((".xcarchive", ".dSYM", ".xcresult")) for part in path.parts)
            or (path.name.startswith(".env") and path.name != ".env.example")
            or path.name == "LocalSigning.xcconfig"):
        issues.append((name, "local or signing artifact"))
    file = root / path
    if not file.is_file():
        continue
    data = file.read_bytes()
    try:
        data.decode("utf-8")
    except UnicodeDecodeError:
        continue  # Binary release assets are audited separately before publication.
    for label, pattern in rules.items():
        if pattern.search(data):
            issues.append((name, label))
    for match in email_pattern.finditer(data):
        address = match.group().lower()
        if not address.endswith((b"@users.noreply.github.com", b"@example.com", b"@example.invalid")):
            issues.append((name, "non-placeholder contact email"))
            break

spec = (root / "project.yml").read_text()
if not re.search(r'^\s*DEVELOPMENT_TEAM:\s*""\s*$', spec, re.MULTILINE):
    issues.append(("project.yml", "non-neutral development team"))
if not re.search(r'^\s*PRODUCT_BUNDLE_IDENTIFIER:\s*com\.example\.sdkshift\s*$', spec, re.MULTILINE):
    issues.append(("project.yml", "non-neutral bundle identifier"))
if "group.$(PRODUCT_BUNDLE_IDENTIFIER)" not in (root / "SDKShift.entitlements").read_text():
    issues.append(("SDKShift.entitlements", "non-neutral App Group"))

for name, label in issues:
    print(f"FAIL publication check: {name}: {label}", file=sys.stderr)
if issues:
    sys.exit(1)
print("PASS publication source checks: neutral signing, ignored artifacts, common credentials, home paths and contact emails")
