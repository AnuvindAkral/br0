#!/usr/bin/env python3
"""Generate/check native orb-hover Swift source offline with pinned, unchanged Rune Rust math."""
from pathlib import Path
import argparse
import hashlib
import json
import math
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "ThirdParty/Rune"
BUILD = ROOT / ".build/rune-hover"
OUTPUT = ROOT / "Sources/VoiceForge/Modules/Config/RuneOrbHover.generated.swift"
REVISION = "21ada395f2f20ba30668882c6213e4cec67a49de"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def independent_bezier(progress):
    def coordinate(time, first, second):
        return 3 * (1 - time) ** 2 * time * first + 3 * (1 - time) * time ** 2 * second + time ** 3
    low, high = 0.0, 1.0
    for _ in range(56):
        middle = (low + high) / 2
        if coordinate(middle, 0.2, 0.2) < progress:
            low = middle
        else:
            high = middle
    return coordinate((low + high) / 2, 0.8, 1.0)


def validate(data):
    source = data.decode()
    body = source.split("private static let samples: [Double] = [", 1)[1].split("]", 1)[0]
    samples = [float(value) for value in re.findall(r"[0-9]+\.[0-9]+", body)]
    require(len(samples) == 1025 and samples[0] == 0 and samples[-1] == 1,
        "Hover samples need 1,025 positions with exact 0/1 endpoints")
    require(all(math.isfinite(value) and 0 <= value <= 1 for value in samples), "Invalid hover sample")
    require(all(first <= second for first, second in zip(samples, samples[1:])), "Hover samples are not monotone")
    maximum = 0.0
    for index in range(8193):
        progress = index / 8192
        location = progress * (len(samples) - 1)
        lower = min(int(location), len(samples) - 2)
        fraction = location - lower
        actual = samples[lower] + (samples[lower + 1] - samples[lower]) * fraction
        maximum = max(maximum, abs(actual - independent_bezier(progress)))
    require(maximum < 0.00001, f"Hover interpolation error {maximum}")
    return maximum


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check generated Swift bytes without changing them")
    options = parser.parse_args()
    provenance = json.loads((VENDOR / "provenance.json").read_text())
    require(provenance["revision"] == REVISION, "Rune source revision differs from the pinned revision")
    for name, record in provenance["files"].items():
        require(hashlib.sha256((VENDOR / name).read_bytes()).hexdigest() == record["sha256"], f"Modified Rune source: {name}")
    BUILD.mkdir(parents=True, exist_ok=True)
    library = BUILD / "librune_easing.rlib"
    subprocess.run(["rustc", "--edition=2024", "--crate-name", "rune_easing", "--crate-type", "rlib",
        "-C", "opt-level=2", str(VENDOR / "easing.rs"), "-o", str(library)], check=True)
    executable = BUILD / "generate-rune-hover"
    subprocess.run(["rustc", "--edition=2024", "--extern", f"rune_easing={library}",
        str(ROOT / "tools/rune-hover/generate.rs"), "-o", str(executable)], check=True)
    first = subprocess.check_output([str(executable)])
    second = subprocess.check_output([str(executable)])
    require(first == second, "Rune generation was not deterministic")
    maximum = validate(first)
    if options.check:
        require(OUTPUT.read_bytes() == first, "Generated hover differs; run script/generate_rune_hover.py")
    else:
        OUTPUT.write_bytes(first)
    tests = BUILD / "rune-easing-tests"
    subprocess.run(["rustc", "--edition=2024", "--test", str(VENDOR / "easing.rs"), "-o", str(tests)], check=True)
    subprocess.run([str(tests)], check=True)
    receipt = {
        "repository": "https://github.com/anomalyco/rune", "revision": REVISION, "license": "MIT",
        "method": "Unmodified upstream crates/rune-motion/src/easing.rs compiled by rustc; its actual Easing::ENTER.eval generates production orb-hover samples",
        "runtime": "Generated Swift CustomAnimation; no Rust binary, Rune renderer, data loader or network at app runtime",
        "preset": "Easing::ENTER = cubic(0.2,0.8,0.2,1)", "durationSeconds": 0.15,
        "sampleCount": 1025, "independentValidationPoints": 8193,
        "maximumInterpolationError": maximum,
        "generatedSwiftSha256": hashlib.sha256(first).hexdigest(),
        "generatorSha256": hashlib.sha256((ROOT / "tools/rune-hover/generate.rs").read_bytes()).hexdigest(),
        "verificationScriptSha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "vendorProvenanceSha256": hashlib.sha256((VENDOR / "provenance.json").read_bytes()).hexdigest(),
        "rustc": subprocess.check_output(["rustc", "--version"], text=True).strip(),
    }
    if not options.check:
        (VENDOR / "generation-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps({"passed": True, "generatedSwiftBytes": len(first), "revision": REVISION,
        "maximumInterpolationError": maximum, "checkedExistingSource": options.check}, indent=2))


if __name__ == "__main__":
    main()
