"""Run with the path to the Debug products directory of a macOS Verse build."""
from contextlib import redirect_stdout, redirect_stderr
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
from unittest.mock import patch
import wave

cli = Path(__file__).resolve().parents[1]
sources = cli.parent / "Sources"


def invoke(*args, expect=0):
    output = io.StringIO()
    with patch.object(sys, "argv", ["verse", *args]), patch("subprocess.run"), \
            redirect_stdout(output), redirect_stderr(output):
        try:
            runpy.run_path(str(cli / "verse"), run_name="__main__")
        except SystemExit as result:
            assert result.code == expect, output.getvalue()
    return json.loads(output.getvalue())


def check(root):
    with wave.open(str(root / "silence.wav"), "w") as audio:
        audio.setparams((1, 2, 44100, 0, "NONE", ""))
        audio.writeframes(bytes(88200))
    subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", str(root / "silence.wav"),
                    str(root / "clip.m4a")], check=True)
    (root / "clip.srt").write_text("1\n00:00:00,000 --> 00:00:00,800\nHello there.\n")
    clip = dict(number="A2-01", id="sample", file="clip.m4a", title="Test", level="A2", speaker="Example")
    manifest = root / "clips.json"
    manifest.write_text(json.dumps(dict(schemaVersion=2, clips=[clip])))
    load = ["import", str(root), "--speaker", "Example"]
    assert invoke(*load, "--dry-run")["completed"] == 0
    assert not invoke("library", "list")["items"]
    assert invoke(*load)["completed"] == 1
    first = invoke("library", "search", "hello")["items"][0]
    assert first["subtitles"] and len(first["playlists"]) == 2
    key = first["id"]
    ops = root / "ops.json"
    create = dict(op="create", name="Practice")
    ops.write_text(json.dumps([create, dict(op="invalid")]))
    assert invoke("apply", str(ops), expect=1)["error"]
    assert len(invoke("library", "list")["playlists"]) == 2
    ops.write_text(json.dumps([create, dict(op="add", name="Practice", ids=[key]),
                               dict(op="rename", id=key, title="New")]))
    assert invoke("apply", str(ops))["completed"] == 3
    assert invoke(*load)["plan"][0].startswith("reuse ")
    result = invoke("library", "list")
    assert len(result["items"]) == 1 and result["items"][0]["title"] == "New"
    assert len(result["items"][0]["playlists"]) == 3
    invoke("playlist", "remove", "Practice", "--ids", key)
    assert invoke("sync", "status")["availability"] == "offline"
    invoke("item", "delete", key, expect=2)
    invoke("item", "delete", key, "--dry-run")
    assert len(invoke("library", "list")["items"]) == 1
    invoke("item", "delete", key, "--confirm")
    assert not invoke("library", "list")["items"]


with tempfile.TemporaryDirectory() as folder:
    tmp = Path(folder)
    os.environ["VERSE_INBOX"] = str(tmp / "inbox")
    invoke("init")
    subprocess.run(["xcrun", "swiftc", "-target", os.uname().machine + "-apple-macos26.0",
                    "-F", sys.argv[1], "-framework", "VerseLibrary", "-framework", "CloudKitData",
                    "-framework", "CloudKitDataStack", "-framework", "TypedIdentifier",
                    str(cli / "Tests/Runner.swift"), *map(str, (sources / "Commands").glob("*.swift")),
                    str(sources / "Services/SubtitleAdapter.swift"), "-o", str(tmp / "runner")], check=True)
    with subprocess.Popen([str(tmp / "runner"), folder], stdout=subprocess.PIPE, text=True) as runner:
        try:
            assert runner.stdout.readline().strip() == "Connected"
            check(tmp)
        finally:
            (tmp / "stop").touch()
    assert runner.returncode == 0
    print("Verse CLI offline smoke test passed")
