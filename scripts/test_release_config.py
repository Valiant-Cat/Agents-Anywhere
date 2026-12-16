"""统一发布版本及工作流依赖回归。"""

import importlib.util
import plistlib
import unittest
from pathlib import Path
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "release_config", Path(__file__).with_name("release-config.py"))
release = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(release)
IOS_BUILD_SPEC = importlib.util.spec_from_file_location(
    "ios_testflight_build",
    Path(__file__).resolve().parents[1] / "ios/scripts/testflight-build.py")
ios_build = importlib.util.module_from_spec(IOS_BUILD_SPEC)
IOS_BUILD_SPEC.loader.exec_module(ios_build)


class ReleaseConfigTest(unittest.TestCase):
    def test_desktop_validation_cannot_publish_or_build_mobile(self):
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/desktop-release.yml").read_text()
        self.assertIn("inputs.desktop_only && github.sha", workflow)
        self.assertIn("if: inputs.desktop_only != true && inputs.reuse_android_run == ''", workflow)
        self.assertIn("if: inputs.desktop_only != true && inputs.reuse_ios_run == ''", workflow)
        self.assertIn("always() && inputs.desktop_only != true && needs.validate.result", workflow)
        self.assertIn('if [[ "$DESKTOP_ONLY" == "true" ]]; then', workflow)
        context_step = workflow.split("- name: 保存发布追溯记录", 1)[1].split("\n  android:", 1)[0]
        self.assertIn("if: inputs.desktop_only != true", context_step)

    def test_release_workflow_dependencies(self):
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/desktop-release.yml").read_text()
        self.assertIn("needs: [validate, build, android, ios]", workflow)
        self.assertIn("needs: [validate, publish]", workflow)
        self.assertIn("scripts/release-reuse.py collect", workflow)
        self.assertNotIn("PACKAGING_COMMIT", workflow)
        android = (root / ".github/workflows/android-release.yml").read_text()
        self.assertIn("apksigner", android)
        self.assertIn("testReleaseUnitTest assembleRelease", android)
        ios = (root / ".github/workflows/ios-testflight.yml").read_text()
        self.assertIn("ref: ${{ inputs.commit || github.sha }}", ios)
        self.assertIn("github.run_attempt", ios)
        self.assertIn("branches:\n      - self-hosted-2.2.0", ios)
        self.assertIn(
            "github.event_name == 'push' && github.ref == 'refs/heads/self-hosted-2.2.0'",
            ios,
        )
        self.assertIn('scripts/release-config.py "v${VERSION}" --github-env', ios)
        self.assertIn(
            "inputs.release_tag != '' || startsWith(github.ref, 'refs/tags/ios-testflight-v')",
            ios,
        )
        self.assertIn('${REF_NAME#ios-testflight-}', ios)
        self.assertIn("release_tag:", ios.split("workflow_dispatch:", 1)[1])
        self.assertIn("testflight-promote.mjs", ios)
        self.assertIn("TESTFLIGHT_EXTERNAL_GROUP", ios)
        self.assertIn("needs.build.outputs.upload == 'true'", ios)
        self.assertIn(
            "marketing_version: ${{ steps.build_record.outputs.marketing_version }}",
            ios,
        )
        self.assertIn(
            "IOS_MARKETING_VERSION: ${{ needs.build.outputs.marketing_version }}",
            ios,
        )

    def test_self_hosted_deploy_can_reuse_fixed_tools_for_a_release_tag(self):
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/deploy-self-hosted.yml").read_text()
        self.assertIn("release_tag:", workflow.split("workflow_dispatch:", 1)[1])
        self.assertIn("reuse_uploaded_files:", workflow.split("workflow_dispatch:", 1)[1])
        self.assertIn("path: release-tools", workflow)
        self.assertIn("release-tools/scripts/deploy-self-hosted.sh", workflow)
        self.assertIn("release-tools/scripts/verify-installers.py", workflow)

    def test_ios_package_declares_export_compliance(self):
        root = Path(__file__).resolve().parents[1]
        plist = plistlib.loads((root / "ios/Agents Anywhere/Info.plist").read_bytes())
        self.assertIs(plist.get("ITSAppUsesNonExemptEncryption"), False)
        self.assertEqual(plist.get("AAProductVersion"), "$(MARKETING_VERSION)")
        project = (
            root / "ios/Agents Anywhere/Agents Anywhere.xcodeproj/project.pbxproj"
        ).read_text()
        self.assertNotIn("AA_PRODUCT_VERSION", project)

    def test_android_sdk_avoids_removed_tools_package(self):
        root = Path(__file__).resolve().parents[1]
        android = (root / ".github/workflows/android-release.yml").read_text()
        sdk_setup = android.split(
            "- uses: android-actions/setup-android@v3\n", 1)[1].split(
            "- uses:", 1)[0]
        self.assertIn("packages: platform-tools", sdk_setup)
        self.assertNotIn("packages: tools", sdk_setup)
        self.assertIn("log-accepted-android-sdk-licenses: false", sdk_setup)

    def test_android_runtime_dependencies_and_failure_reports(self):
        root = Path(__file__).resolve().parents[1]
        android = (root / ".github/workflows/android-release.yml").read_text()
        self.assertIn("tasks.withType(org.gradle.api.tasks.testing.Test)", android)
        self.assertIn("robolectric.dependency.repo.url", android)
        self.assertIn("https://repo.maven.apache.org/maven2", android)
        self.assertIn('--init-script "$RUNNER_TEMP/robolectric-ci.gradle"', android)
        self.assertIn("exceptionFormat = 'full'", android)
        self.assertIn("if: failure()", android)
        self.assertIn("android/app/build/test-results/", android)
        self.assertIn("android/app/build/reports/tests/", android)

    def test_self_hosted_version(self):
        values = release.release_config("v2.2.0.3", "2.2.0.3")
        self.assertEqual(values["RELEASE_PACKAGE_VERSION"], "2.2.10003")
        self.assertRegex(values["IOS_MARKETING_VERSION"], r"^\d+\.\d+\.\d+$")
        self.assertEqual(values["ANDROID_VERSION_NAME"], "2.2.0.3")
        self.assertEqual(values["ANDROID_VERSION_CODE"], "202000003")

    def test_three_part_version(self):
        self.assertEqual(release.release_config("v2.3.1", "2.3.1")[
            "RELEASE_PACKAGE_VERSION"], "2.3.1")

    def test_ios_testflight_version_config(self):
        train = release.load_ios_testflight_version()
        self.assertRegex(train["release_line"], r"^\d+\.\d+\.\d+$")
        self.assertRegex(train["marketing_version"], r"^\d+\.\d+\.\d+$")

    def test_ios_app_version_is_stable_within_release_line(self):
        train = {"release_line": "2.2.0", "marketing_version": "2.2.10016"}
        self.assertEqual(
            release.resolve_ios_marketing_version(
                "2.2.0.17", "2.2.10017", train),
            "2.2.10016",
        )
        self.assertEqual(
            release.resolve_ios_marketing_version(
                "2.2.0.18", "2.2.10018", train),
            "2.2.10016",
        )
        self.assertEqual(
            release.resolve_ios_marketing_version("2.3.0", "2.3.0", train),
            "2.3.0",
        )

    def test_ios_build_unifies_product_and_testflight_versions(self):
        versions = ios_build.release_versions({
            "RELEASE_VERSION": "2.2.0.18",
            "RELEASE_PACKAGE_VERSION": "2.2.10018",
            "IOS_MARKETING_VERSION": "2.2.10016",
        })
        self.assertEqual(versions["product_version"], "2.2.10016")
        self.assertEqual(versions["package_version"], "2.2.10016")
        self.assertEqual(versions["marketing_version"], "2.2.10016")
        fallback = ios_build.release_versions({
            "RELEASE_VERSION": "2.2.0.18",
            "RELEASE_PACKAGE_VERSION": "2.2.10018",
        })
        self.assertEqual(fallback, {
            "product_version": "2.2.10018",
            "package_version": "2.2.10018",
            "marketing_version": "2.2.10018",
        })
        with self.assertRaises(ValueError):
            ios_build.release_versions({"IOS_MARKETING_VERSION": "2.2.0.18"})

    def test_android_code_is_monotonic(self):
        versions = ["2.2.0.1", "2.2.0.2", "2.2.0.9999", "2.2.1", "2.3.0"]
        codes = [int(release.release_config(f"v{v}", v)["ANDROID_VERSION_CODE"])
                 for v in versions]
        self.assertEqual(codes, sorted(set(codes)))
        self.assertLess(codes[-1], 2_100_000_000)

    def test_reject_bad_versions(self):
        for version in ["2.2.0.0", "2.2.0.10000", "2.2.1.1", "2.2.0-rc.1",
                        "21.0.0", "2.100.0", "2.2.100"]:
            with self.subTest(version=version), self.assertRaises(ValueError):
                release.release_config(f"v{version}", version)
        with self.assertRaises(ValueError):
            release.release_config("v2.2.0.3", "2.2.0.2")

    def test_missing_secrets_only_print_names(self):
        with patch.dict("os.environ", {}, clear=True):
            with self.assertRaisesRegex(ValueError, "ANDROID_KEYSTORE_BASE64"):
                release.check_secrets()

    def test_valid_secrets_and_origin(self):
        names = [
            "IOS_TEAM_ID", "IOS_BUNDLE_ID", "IOS_CERTIFICATE_P12",
            "IOS_CERTIFICATE_PASSWORD", "IOS_PROFILE", "ASC_PRIVATE_KEY",
            "ASC_KEY_ID", "ASC_ISSUER_ID", "ANDROID_KEYSTORE_BASE64",
            "ANDROID_KEYSTORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD",
        ]
        env = {name: "仅供测试" for name in names}
        env["CLOUD_SERVER_URL"] = "https://example.com"
        with patch.dict("os.environ", env, clear=True):
            release.check_secrets()
            for origin in ["http://example.com", "https://user:pass@example.com",
                           "https://example.com/path", "https://example.com?token=x"]:
                with patch.dict("os.environ", {"CLOUD_SERVER_URL": origin}):
                    with self.assertRaises(ValueError):
                        release.check_secrets()


if __name__ == "__main__":
    unittest.main()
