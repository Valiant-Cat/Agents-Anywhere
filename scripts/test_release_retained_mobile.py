"""独立移动版本保留策略的安全边界回归。"""

import importlib.util
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
import zipfile
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "retained", Path(__file__).with_name("retained-mobile.py"))
retained = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(retained)


class RetainedMobileTest(unittest.TestCase):
    def setUp(self):
        self.record = retained.policy("v2.2.0.4")

    def api(self, endpoint):
        record = self.record
        if "/git/ref/" in endpoint:
            return {"object": {"type": "commit", "sha": record["source_commit"]}}
        if "/attempts/" in endpoint:
            return {"jobs": [
                {"id": source["job"], "name": f"{platform} / build",
                 "conclusion": "success", "steps": [
                     {"name": name, "conclusion": "success"} for name in (
                         "配置版本与签名", "测试与构建正式 APK", "核验签名和安装包版本",
                         "配置签名材料", "编译与测试", "上传构建", "保存构建记录")]}
                for platform, source in record["platforms"].items()]}
        if "/artifacts/" in endpoint:
            source = next(item for item in record["platforms"].values()
                          if endpoint.endswith(str(item["artifact"])))
            return {**source, "expired": False, "workflow_run": {"id": int(record["run"])}}
        return {"head_sha": record["workflow_commit"], "run_attempt": record["attempt"],
                "path": ".github/workflows/desktop-release.yml",
                "event": "workflow_dispatch", "status": "completed"}

    def download(self, repository, run, name, directory):
        directory.mkdir(parents=True)
        if name.startswith("ios-"):
            (directory / "build-record.json").write_text(json.dumps({
                "commit": self.record["source_commit"], "release_version": "2.2.0.3",
                "package_version": "2.2.10003", "build": "14.1", "upload_requested": True}))
        else:
            (directory / "Agents-Anywhere-latest.apk").write_bytes(b"apk")
            (directory / "Agents-Anywhere-latest.apk.sha256").write_text("测试校验")

    def collect(self, api=None, downloader=None):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            destination = root / "assets"
            destination.mkdir()
            def artifact_download(repository, source, directory):
                (downloader or self.download)(
                    repository, self.record["run"], source["name"], directory)
            with patch.object(retained, "download_artifact", side_effect=artifact_download):
                retained.collect(self.record, self.record["repository"], destination,
                                 root / "cache", api or self.api,
                                 lambda *_: None)
            self.assertTrue((destination / "Agents-Anywhere-latest.apk").is_file())

    def test_explicit_version_only(self):
        self.assertIsNone(retained.policy("v2.2.0.3"))
        self.assertIsNone(retained.policy("v2.2.0.5"))
        self.assertEqual(self.record["source_tag"], "v2.2.0.3")

    def test_verified_old_version_is_retained(self):
        self.collect()

    def test_changed_attempt_tag_artifact_and_failed_steps_rejected(self):
        for kind in ("attempt", "tag", "digest", "expired", "steps"):
            def api(endpoint):
                value = self.api(endpoint)
                if kind == "attempt" and "/runs/" in endpoint and "/attempts/" not in endpoint:
                    value["run_attempt"] = 3
                if kind == "tag" and "/git/ref/" in endpoint:
                    value["object"]["sha"] = "0" * 40
                if "/artifacts/" in endpoint:
                    if kind == "digest":
                        value["digest"] = "其他附件"
                    if kind == "expired":
                        value["expired"] = True
                if kind == "steps" and "/attempts/" in endpoint:
                    value["jobs"][1]["steps"] = []
                return value
            with self.subTest(kind=kind), self.assertRaises(ValueError):
                self.collect(api)

    def test_old_ios_cannot_claim_new_version_or_skip_upload(self):
        for field, value in (("commit", "0" * 40), ("release_version", "2.2.0.4"),
                             ("package_version", "2.2.10004"), ("build", "14.2"),
                             ("upload_requested", False)):
            def download(repository, run, name, directory):
                self.download(repository, run, name, directory)
                if name.startswith("ios-"):
                    path = directory / "build-record.json"
                    record = json.loads(path.read_text())
                    path.write_text(json.dumps({**record, field: value}))
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.collect(downloader=download)

    def test_tag_push_skips_both_mobile_jobs(self):
        workflow = (Path(__file__).resolve().parents[1] /
                    ".github/workflows/desktop-release.yml").read_text()
        for platform in ("android", "ios"):
            block = workflow.split(f"\n  {platform}:\n", 1)[1].split("\n\n", 1)[0]
            self.assertIn("needs.validate.outputs.retain_mobile != 'true'", block)
        self.assertIn("retain_mobile: ${{ steps.reuse.outputs.retain_mobile }}", workflow)

    def test_download_checks_archive_digest_and_paths(self):
        for invalid in ("digest", "path", "none"):
            with tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                archive = root / "fixture.zip"
                with zipfile.ZipFile(archive, "w") as package:
                    package.writestr("../outside" if invalid == "path" else "record.json", "{}")
                data = archive.read_bytes()
                source = {"artifact": 1, "digest": "sha256:" + hashlib.sha256(data).hexdigest()}
                if invalid == "digest":
                    source["digest"] = "sha256:" + "0" * 64
                def download(*args, **kwargs):
                    kwargs["stdout"].write(data)
                with patch.object(retained.subprocess, "run", side_effect=download):
                    if invalid == "none":
                        retained.download_artifact("owner/repo", source, root / "output")
                        self.assertTrue((root / "output/record.json").is_file())
                    else:
                        with self.assertRaises(ValueError):
                            retained.download_artifact("owner/repo", source, root / "output")


if __name__ == "__main__":
    unittest.main()
