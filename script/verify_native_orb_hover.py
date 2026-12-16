#!/usr/bin/env python3
"""Probe the real SwiftUI Talk control with inputs local to an isolated, offscreen AppKit host."""
from pathlib import Path
import hashlib
import json
import os
import platform
import subprocess

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".build/wing-hover-evidence"


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    config = ROOT / "Sources/VoiceForge/Modules/Config"
    inputs = {name: (config / name).read_bytes() for name in
        ["NotchHubView.swift", "NotchOverlay.swift", "WingLook.swift", "Br0Orb.swift", "RuneOrbHover.generated.swift"]}
    source = inputs["NotchHubView.swift"].decode()
    control = source.split("private struct NotchTalkControl: View {", 1)[1].split("private struct NotchTransportButtonStyle", 1)[0]
    control = "import SwiftUI\n\nstruct NotchTalkControl: View {" + control
    callback = "guard let location else { pointer.move(nil); return }"
    if source.count(callback) != 1:
        raise ValueError("The production pointer callback changed. Update the probe.")
    control = control.replace(callback, 'HoverEvidence.phases.append(location == nil ? "ended" : "active")\n' + callback)
    control = control.replace("if offset != next { offset = next }",
        "if offset != next { offset = next; HoverEvidence.offsets.append(next.map { [Double($0.width), Double($0.height)] } ?? []) }")
    control += "\nenum NotchHubView { static let powder = Color(red: 0.72, green: 0.85, blue: 0.93) }\n"
    (WORK / "NotchTalkControl.swift").write_text(control)
    overlay = inputs["NotchOverlay.swift"].decode()
    start = overlay.index("private final class NotchPanel:")
    end = overlay.index("private final class NotchHostingView:", start)
    panel = overlay[start:end].replace("private final class NotchPanel:", "class NotchPanel:", 1)
    (WORK / "PointerRouting.swift").write_text("import SwiftUI\n\n" + panel)
    for name in ["Br0Orb.swift", "RuneOrbHover.generated.swift", "WingLook.swift"]:
        (WORK / name).write_bytes(inputs[name])
    orb = WORK / "Br0Orb.swift"
    text = orb.read_text().replace(".onAppear { clock.setRunning(active, level: level) }",
        ".onAppear { HoverEvidence.systemReduceMotion = reduceMotion; HoverEvidence.active.append(active); clock.setRunning(active, level: level) }")
    text = text.replace(".onChange(of: active) { _, running in clock.setRunning(running, level: level) }",
        ".onChange(of: active) { _, running in HoverEvidence.active.append(running); clock.setRunning(running, level: level) }")
    orb.write_text(text)
    executable = WORK / "native-orb-hover-probe"
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = str(WORK / "module-cache")
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", "-target", f"{platform.machine()}-apple-macos14.0",
        "-module-cache-path", str(WORK / "module-cache"), str(WORK / "NotchTalkControl.swift"),
        str(orb), str(WORK / "RuneOrbHover.generated.swift"), str(WORK / "WingLook.swift"),
        str(WORK / "PointerRouting.swift"), str(ROOT / "script/native_orb_hover_probe.swift"),
        "-o", str(executable)], env=environment, check=True)
    subprocess.run([str(executable), str(WORK / "report.json")], check=True, timeout=20)
    report = json.loads((WORK / "report.json").read_text())
    report["sourceSha256"] = {str((config / name).relative_to(ROOT)): hashlib.sha256(data).hexdigest()
        for name, data in inputs.items()}
    report["currentSourcesMatchSnapshot"] = all((config / name).read_bytes() == data for name, data in inputs.items())
    for scenario in report["scenarios"]:
        stages = {step["stage"]: step for step in scenario["stages"]}
        moving = scenario["syntheticVisibility"] and scenario["allowsMotion"] and scenario["systemReduceMotion"] is False
        if moving:
            lifecycle = (stages["enter"]["orbAnimationEligibility"][-1:] == [True]
                and len(stages["move"]["pointerOffsets"]) >= 2
                and stages["move"]["pointerOffsets"][-1] != stages["enter"]["pointerOffsets"][-1]
                and stages["exit"]["orbAnimationEligibility"][-1:] == [False]
                and stages["exit"]["hoverPhases"][-1:] == ["ended"])
        else:
            lifecycle = stages["exit"]["hoverPhases"] == [] and True not in stages["exit"]["orbAnimationEligibility"]
        scenario["verifiedLifecycle"] = (scenario["registered"] and scenario["boundsWidth"] > 0
            and scenario["boundsHeight"] > 0 and not scenario["hoverTriggeredTalk"] and lifecycle)
    report["verifiedHoverEventRouting"] = (all(s["verifiedLifecycle"] for s in report["scenarios"]) and
        any(s["hoverCallbacksObserved"] for s in report["scenarios"]))
    report["pointerClickScenariosWithObservedAction"] = sum(s["localPointerClickActions"] == 1 for s in report["scenarios"])
    report["instrumentation"] = "Production pointer router and control source with logging. A test subclass can report its offscreen window visible. No global inputs or microphone."
    (WORK / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    if not report["verifiedHoverEventRouting"]:
        raise SystemExit("Offscreen router lifecycle regression or unavailable render host")


if __name__ == "__main__":
    main()
