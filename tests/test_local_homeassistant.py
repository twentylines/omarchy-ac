import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SETUP = ROOT / "setup-homeassistant.sh"
CLEANUP = ROOT / "uninstall-local-homeassistant.sh"
CONTAINER_ID = "a" * 64


class LocalHomeAssistantTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        data = self.home / "data home"
        self.config = data / "omarchy/homeassistant"
        self.marker = self.config / ".sai.homeassistant-ac.owner"
        self.payload = self.config / "configuration.yaml"
        self.log = self.home / "commands"
        self.log.touch()
        self.env = {
            "HOME": str(self.home),
            "XDG_DATA_HOME": str(data),
            "PATH": f"{self.home}:{os.defpath}",
            "PYTHON": sys.executable,
            "ID": CONTAINER_ID,
            "CONFIG": str(self.config),
        }
        self.stub("python3", """
if [[ "$2" == http://127.0.0.1:8123 ]]; then exit 0; fi
exec "$PYTHON" "$@"
""")
        self.stub("omarchy", 'echo omarchy >> "$HOME/commands"')
        self.stub("ssh", """
echo "$*" >> "$HOME/commands"
while [[ "$#" -gt 0 && "$1" != bash ]]; do shift; done
[[ "$1" == bash ]] || exit 1
export USER=test HOME="$HOME/remote"
exec "$@"
""")
        self.stub("pkexec", "exit 1")
        self.stub("docker", """
echo "$*" >> "$HOME/commands"
case "$1 $2" in
  "container ls")
    [[ "$FAIL" != list ]] || exit 1
    if [[ "$PRESENT" == yes ]]; then echo "$ID"; fi ;;
  "container inspect")
    [[ "$FAIL" != inspect && "${!#}" == "$ID" ]] || exit 1
    echo "${LABEL-true}|${RUNNING-true}|bind|${MOUNT-$CONFIG}" ;;
  "rm "*)
    if [[ "$FAIL" == marker ]]; then rm "$CONFIG/.sai.homeassistant-ac.owner"; fi
    [[ "$FAIL" != rm ]] ;;
  "stop "*) [[ "$FAIL" != stop ]] ;;
  "info "|"image inspect"|"run "*|"start "*) exit 0 ;;
  *) exit 1 ;;
esac
""")

    def stub(self, name, body):
        path = self.home / name
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o700)

    def invoke(self, script, *args, success=True, **env):
        result = subprocess.run(
            ["bash", script, *args], env={**self.env, **env},
            capture_output=True, text=True, timeout=5,
        )
        self.assertEqual(result.returncode == 0, success, result)
        if script == SETUP:
            self.assertEqual(json.loads(result.stdout)["ok"], success)
        return result

    def install(self):
        self.invoke(SETUP)
        self.assertTrue(self.marker.is_file())
        self.assertEqual(self.marker.stat().st_mode & 0o777, 0o600)
        self.payload.write_text("keep")
        self.log.write_text("")

    def assert_preserved(self):
        self.assertEqual(self.payload.read_text(), "keep")
        self.assertNotRegex(self.log.read_text(), r"(?m)^(stop |rm |omarchy)")

    def test_new_install_and_explicit_cleanup(self):
        self.install()
        self.invoke(CLEANUP, PRESENT="yes")
        self.assertFalse(self.config.exists())
        self.assertIn(f"stop --time 60 {CONTAINER_ID}\nrm {CONTAINER_ID}", self.log.read_text())

    def test_already_stopped_container(self):
        self.install()
        self.invoke(CLEANUP, PRESENT="yes", RUNNING="false")
        self.assertNotIn("stop ", self.log.read_text())
        self.assertFalse(self.config.exists())

    def test_verified_data_without_container_and_repeat_cleanup(self):
        self.install()
        self.invoke(CLEANUP)
        self.assertFalse(self.config.exists())
        self.invoke(CLEANUP)

    def test_existing_directory_never_adopted_even_on_legacy_restart(self):
        self.config.mkdir(parents=True)
        self.payload.write_text("keep")
        self.invoke(SETUP, success=False)
        self.invoke(SETUP, PRESENT="yes", RUNNING="false")
        self.assertIn(f"start {CONTAINER_ID}", self.log.read_text())
        self.assertFalse(self.marker.exists())
        self.invoke(CLEANUP, success=False)
        self.invoke(ROOT / "uninstall-plugin.sh", "--remove-local-homeassistant",
                    "--remove-local-data", PRESENT="yes", success=False)
        self.assert_preserved()

    def test_invalid_marker_and_symlinks(self):
        self.install()
        saved = self.home / "original"
        self.marker.rename(saved)
        self.marker.write_text(saved.read_text() + "invalid")
        self.invoke(CLEANUP, success=False)
        self.marker.unlink()
        self.marker.symlink_to(saved)
        self.invoke(CLEANUP, success=False)
        self.marker.unlink()
        saved.rename(self.marker)
        target = self.home / "moved"
        self.config.rename(target)
        self.config.symlink_to(target)
        self.invoke(CLEANUP, success=False)
        self.assert_preserved()

    def test_remove_app_and_logger_keeps_local_server(self):
        self.install()
        history = self.home / "remote/.local/state/omarchy/homeassistant-ac-temperature.json"
        history.parent.mkdir(parents=True)
        history.write_text("{}")
        self.invoke(ROOT / "uninstall-plugin.sh", "--remove-local-data",
                    "--remove-external-history", "--ssh-target", "test@192.0.2.1")
        self.assertFalse(history.exists())
        self.assertEqual(self.payload.read_text(), "keep")
        self.assertNotIn("container", self.log.read_text())
        self.assertIn("omarchy", self.log.read_text())

    def test_custom_history_requires_matching_logger_configuration(self):
        remote = self.home / "remote"
        config = remote / ".config/omarchy/homeassistant-ac-history.json"
        config.parent.mkdir(parents=True)
        history = remote / "custom.json"
        history.write_text("{}")
        args = ["--remove-external-history", "--ssh-target", "test@host",
                "--history-path", "~/custom.json"]
        self.invoke(ROOT / "uninstall-plugin.sh", *args)
        self.assertTrue(history.is_file())
        config.write_text(json.dumps({"history_path": "~/custom.json"}))
        self.invoke(ROOT / "uninstall-plugin.sh", *args)
        self.assertFalse(history.exists())

    def test_full_cleanup_stops_before_ssh_when_ownership_is_missing(self):
        self.install()
        self.marker.unlink()
        self.invoke(ROOT / "uninstall-plugin.sh", "--remove-everything",
                    "--ssh-target", "test@host", success=False)
        self.assertEqual(self.log.read_text(), "")
        self.assert_preserved()

    def test_copied_marker_does_not_authorize_another_directory(self):
        self.install()
        record = self.marker.read_bytes()
        self.config.rename(self.home / "original")
        self.config.mkdir()
        self.marker.write_bytes(record)
        self.payload.write_text("keep")
        self.invoke(CLEANUP, success=False)
        self.assert_preserved()

    def test_docker_failures_and_unverified_container_leave_install_intact(self):
        self.install()
        for env in (dict(FAIL="list"), dict(FAIL="inspect"), dict(LABEL="false"),
                    dict(MOUNT="/elsewhere"), dict(RUNNING="unknown")):
            with self.subTest(env=env):
                self.invoke(CLEANUP, PRESENT="yes", success=False, **env)
                self.assert_preserved()

    def test_failed_removal_or_changed_marker_preserves_data(self):
        self.install()
        for failure in ("stop", "rm", "marker"):
            with self.subTest(failure=failure):
                self.invoke(CLEANUP, PRESENT="yes", FAIL=failure, success=False)
                self.assertEqual(self.payload.read_text(), "keep")
