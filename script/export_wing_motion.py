#!/usr/bin/env python3
"""Make a synthetic offscreen Wing preview; never launches the packaged app.

The two native fixture passes differ only in their render-only background
opacity, allowing native text, cover and controls to remain an exact RGBA layer.
The production Kawarp engine is compiled unchanged into a GPU frame exporter.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".build/wing-motion-evidence"
HARNESS = WORK / "harness"
OUTPUT = ROOT / "docs/design/notch-concepts-2026-11-25/motion"


def run(arguments, **kwargs):
    subprocess.run([str(value) for value in arguments], check=True, **kwargs)


def audit(video, frames):
    metadata = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", str(video)
    ]))
    stream = metadata["streams"][0]
    assert stream["codec_name"] == "h264" and stream["pix_fmt"] == "yuv420p"
    assert (stream["width"], stream["height"]) == (1440, 650)
    assert stream["nb_frames"] == "144" and stream["avg_frame_rate"] == "24/1"
    assert abs(float(metadata["format"]["duration"]) - 6) < 0.01
    def rgba(index):
        return subprocess.check_output(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i",
            str(frames / f"frame-{index:04d}.png"), "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgba", "-"])
    first, later = rgba(0), rgba(18)
    inside_sum = inside_changed = inside_count = outside_changed = 0
    for y in range(650):
        for x in range(1440):
            offset = (y * 1440 + x) * 4
            changes = [abs(first[offset + channel] - later[offset + channel]) for channel in range(3)]
            if 148 <= x < 748 and 140 <= y < 384:
                inside_sum += sum(changes)
                inside_changed += max(changes) > 2
                inside_count += 1
            else:
                outside_changed += max(changes) > 0
    assert outside_changed == 0, "A quiet native surface changed outside the music bay"
    mean = inside_sum / (inside_count * 3 * 255)
    fraction = inside_changed / inside_count
    assert mean > 0.001 and fraction > 0.05, "No visible music-bay motion found"
    quiet = [(310, 14), (560, 176), (465, 38), (330, 168), (335, 80)]
    for point_x, point_y in quiet:
        x, y = 100 + point_x * 2, 60 + point_y * 2
        offset = (y * 1440 + x) * 4
        assert list(first[offset:offset + 4]) == [0, 0, 0, 255]
    return {"passed": True, "codec": stream["codec_name"], "pixelFormat": stream["pix_fmt"],
        "dimensions": [1440, 650], "durationSeconds": float(metadata["format"]["duration"]),
        "frames": int(stream["nb_frames"]), "fps": stream["avg_frame_rate"],
        "compositedMusicMeanRGBDeltaAt0_75Seconds": mean,
        "compositedMusicChangedPixelFractionAt0_75Seconds": fraction,
        "changedPixelsOutsideMusicBay": outside_changed,
        "cameraCalendarHeaderFooterQuietPointsOpaqueBlack": True,
        "note": "PNG frame comparisons precede lossy MP4 encoding; fps is an export setting, not measured live cadence."}


def finish():
    sources = sorted((WORK / "production").glob("*.swift"))
    frames = WORK / "frames"
    video = OUTPUT / "wing-native-kawarp.mp4"
    run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-framerate", "24",
         "-i", frames / "frame-%04d.png", "-an", "-c:v", "libx264", "-crf", "19",
         "-pix_fmt", "yuv420p", "-movflags", "+faststart", video])
    (OUTPUT / "verification.json").write_text(json.dumps(audit(video, frames), indent=2) + "\n")
    manifest = {
        "method": "Unchanged production Metal engine GPU readback plus native fixture foreground matte; offscreen composition, not a live desktop recording.",
        "fps": 24, "durationSeconds": 6, "frames": 144,
        "syntheticSource": "96×96 blue/orange split; no real player or personal data",
        "sourceSha256": {"Sources/VoiceForge/Modules/Config/" + path.name: hashlib.sha256(path.read_bytes()).hexdigest() for path in sources},
        "videoSha256": hashlib.sha256(video.read_bytes()).hexdigest(),
    }
    (OUTPUT / "provenance.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(video, flush=True)


def main():
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("--prepare-only", action="store_true")
    arguments.add_argument("--finish-only", action="store_true")
    options = arguments.parse_args()
    if options.finish_only:
        finish()
        return
    OUTPUT.mkdir(parents=True, exist_ok=True)
    HARNESS.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ROOT / "Sources", HARNESS / "Sources", dirs_exist_ok=True)
    shutil.copy2(ROOT / "Package.swift", HARNESS / "Package.swift")
    production = WORK / "production"
    production.mkdir(exist_ok=True)
    source_names = ["NotchKawarpRenderer.swift", "NotchKawarpShader.swift", "NotchArtworkBackdrop.swift"]
    for name in source_names + ["NotchHubView.swift", "NotchOverlay.swift", "Br0Orb.swift", "NotchMotion.swift", "RuneOrbHover.generated.swift", "WingLook.swift"]:
        shutil.copy2(HARNESS / "Sources/VoiceForge/Modules/Config" / name, production / name)
    tests = HARNESS / "Tests/VoiceForgeTests"
    tests.mkdir(parents=True, exist_ok=True)
    fixture = (ROOT / "Tests/VoiceForgeTests/NotchDesignRenderTests.swift").read_text()
    fixture = fixture.replace('["bright", "dark", "multicolor"]', '["multicolor"]')
    fixture = fixture.replace('["playing", "paused", "motion-disabled"]', '["motion-disabled"]')
    # These assertions apply to opaque production fixtures, not the clear matte.
    start = fixture.index('                // Quiet interior patches')
    end = fixture.index('                host.window?.contentView = nil', start)
    fixture = fixture[:start] + fixture[end:]
    fixture = fixture.replace('        #expect(leftFloor > 0.95)', '        if !Self.isMotionChrome { #expect(leftFloor > 0.95) }')
    fixture = fixture.replace('        #expect(rightFloor > 0.95)', '        if !Self.isMotionChrome { #expect(rightFloor > 0.95) }')
    fixture = fixture.replace('.background(.black)', '.background(Self.isMotionChrome ? Color.clear : Color.black)')
    fixture = fixture.replace('    private static var retainedWindows:',
        '    private static var isMotionChrome: Bool { ProcessInfo.processInfo.environment["BR0_MOTION_CHROME"] == "1" }\n\n    private static var retainedWindows:')
    (tests / "NotchDesignRenderTests.swift").write_text(fixture)
    hub = HARNESS / "Sources/VoiceForge/Modules/Config/NotchHubView.swift"
    text = hub.read_text()
    for token in ["let gap: CGFloat = 16", "let orbWidth: CGFloat = 72", "* 0.64", "RoundedRectangle(cornerRadius: 16)"]:
        assert token in text, "Production layout changed; review export geometry before rendering"
    text = text.replace('.background(.black)',
        '.background(ProcessInfo.processInfo.environment["BR0_MOTION_CHROME"] == "1" ? Color.clear : Color.black)')
    hub.write_text(text)
    backdrop = HARNESS / "Sources/VoiceForge/Modules/Config/NotchArtworkBackdrop.swift"
    text = backdrop.read_text()
    assert '.overlay(.black.opacity(0.58))' in text, "Production scrim changed; review the preview and contrast audit"
    text = text.replace('.overlay(.black.opacity(0.58))',
        '.overlay(.black.opacity(0.58))\n        .opacity(ProcessInfo.processInfo.environment["BR0_MOTION_CHROME"] == "1" ? 0 : 1)')
    backdrop.write_text(text)
    environment = os.environ.copy()
    environment["BR0_RENDER_DESIGN"] = "1"
    environment["CLANG_MODULE_CACHE_PATH"] = str(ROOT / ".build/cache/clang")
    environment["SWIFTPM_MODULECACHE_OVERRIDE"] = str(ROOT / ".build/cache/swift")
    developer_dir = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    testing_plugin = developer_dir / "usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
    for kind in ["base", "chrome"]:
        destination = WORK / kind
        destination.mkdir(exist_ok=True)
        environment["BR0_RENDER_OUTPUT"] = str(destination)
        environment["BR0_MOTION_CHROME"] = "1" if kind == "chrome" else "0"
        log = WORK / f"{kind}-render.log"
        arguments = ["swift", "test", "--disable-sandbox", "--disable-xctest", "--filter", "renderMusicArtworkStaysInsideItsCardAcrossPlaybackAndAccessibilityStates"]
        if developer_dir.name == "CommandLineTools" and testing_plugin.is_file():
            arguments += ["-Xswiftc", "-load-plugin-library", "-Xswiftc", str(testing_plugin)]
        if kind == "chrome":
            arguments.insert(2, "--skip-build")
        with log.open("w") as stream:
            run(arguments, cwd=HARNESS, env=environment, stdout=stream, stderr=subprocess.STDOUT)
        print(f"Native {kind} fixture rendered", flush=True)
    sources = [production / name for name in source_names]
    # Only a limits type is needed from the media adapter; no media service starts.
    stubs = WORK / "MediaArtworkLimits.swift"
    stubs.write_text('enum NotchMediaArtwork { static let maximumThumbnailBytes = 128 * 1_024; static let thumbnailDimension = 128 }\n')
    executable = WORK / "wing-motion-exporter"
    run(["swiftc", "-parse-as-library", "-module-cache-path", WORK / "module-cache", *sources,
         stubs, ROOT / "script/wing_motion_exporter.swift", "-o", executable], env=environment)
    frames = WORK / "frames"
    frames.mkdir(exist_ok=True)
    if options.prepare_only:
        print(executable, flush=True)
        return
    run([executable, WORK / "base/artwork-multicolor-motion-disabled.png",
         WORK / "chrome/artwork-multicolor-motion-disabled.png", frames, OUTPUT])
    finish()


if __name__ == "__main__":
    main()
