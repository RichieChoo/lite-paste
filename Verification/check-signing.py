"""Check update identity across different code, and reject unrelated signatures."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]


def run(args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout


def requirement(app):
    return run(["codesign", "-d", "-r-", str(app)]).strip().split("=> ", 1)[1]


with tempfile.TemporaryDirectory(prefix="signature-check-", dir=root / ".build") as work:
    programs = [Path(work) / name for name in ("one", "two", "unrelated")]
    for index, program in enumerate(programs):
        run(["xcrun", "clang", "-x", "c", "-o", str(program), "-"], input=f"int main(void) {{ return {index}; }}")
        run(["codesign", "-f", "-s", "-", "--identifier", "com.sleepworks.r1", str(program)])
    assert requirement(programs[0]) != requirement(programs[1]), "Ad-hoc baseline unexpectedly stable"
    print("Baseline: differing ad-hoc builds have differing designated requirements.")
    for program in programs[:2]:
        run(["python3", str(root / "scripts/sign-app.py"), str(program)])
    first = requirement(programs[0])
    assert first == requirement(programs[1])
    assert "certificate leaf" in first and "cdhash" not in first
    run(["codesign", "--verify", "--strict", "-R", "=" + first, str(programs[1])])
    rejected = subprocess.run(["codesign", "--verify", "--strict", "-R", "=" + first, str(programs[2])], capture_output=True)
    assert rejected.returncode != 0, "Same identifier without the r1 certificate must be rejected"
    print("PASS: updated code keeps the same certificate-bound identity; unrelated same-ID code rejected.")
