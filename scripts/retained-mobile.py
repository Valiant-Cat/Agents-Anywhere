"""核验已审查的独立移动版本来源，不补造旧运行的 release-context。"""

import json
import hashlib
from pathlib import Path
import shutil
import subprocess
import zipfile


ROOT = Path(__file__).resolve().parents[1]


def policy(tag):
    # 仅显式归档的版本启用保留策略，不能由 dispatch 输入绕过来源校验。
    if tag != "v2.2.0.4":
        return None
    record = json.loads((ROOT / "docs/releases/2.2.0.4-mobile-sources.json").read_text())
    if (record["schema"] != 1 or record["release_tag"] != tag
            or record["source_tag"] == tag
            or set(record["platforms"]) != {"android", "ios"}
            or any(f"v{item['version']}" != record["source_tag"]
                   for item in record["platforms"].values())):
        raise ValueError("独立移动版本来源策略无效")
    return record


def download_artifact(repository, source, directory):
    directory.mkdir(parents=True, exist_ok=False)
    archive = directory.parent / f"{source['artifact']}.zip"
    with archive.open("wb") as output:
        subprocess.run(["gh", "api",
                        f"repos/{repository}/actions/artifacts/{source['artifact']}/zip"],
                       stdout=output, check=True, timeout=600)
    with archive.open("rb") as file:
        digest = "sha256:" + hashlib.file_digest(file, "sha256").hexdigest()
    if digest != source["digest"]:
        raise ValueError("移动附件下载内容与归档摘要不一致")
    with zipfile.ZipFile(archive) as package:
        for item in package.infolist():
            path = Path(item.filename)
            if (path.is_absolute() or ".." in path.parts
                    or (item.external_attr >> 16) & 0o170000 == 0o120000):
                raise ValueError("移动附件包含不安全路径")
        package.extractall(directory)


def collect(record, repository, destination, cache, api, verify_asset,
            preflight=False):
    if record["repository"] != repository:
        raise ValueError("移动来源仓库不一致")
    run = record["run"]
    metadata = api(f"repos/{repository}/actions/runs/{run}")
    if (metadata["head_sha"] != record["workflow_commit"]
            or metadata["run_attempt"] != record["attempt"]
            or metadata["path"] != ".github/workflows/desktop-release.yml"
            or metadata["event"] != "workflow_dispatch"
            or metadata["status"] != "completed"):
        raise ValueError("移动来源运行或尝试已变化，需重新审查")
    tag = api(f"repos/{repository}/git/ref/tags/{record['source_tag']}")["object"]
    if tag["type"] == "tag":
        tag = api(f"repos/{repository}/git/tags/{tag['sha']}")["object"]
    if tag["type"] != "commit" or tag["sha"] != record["source_commit"]:
        raise ValueError("移动来源标签源码不一致")
    jobs = api(
        f"repos/{repository}/actions/runs/{run}/attempts/{record['attempt']}/jobs?per_page=100"
    )["jobs"]
    required = {
        "android": ("配置版本与签名", "测试与构建正式 APK", "核验签名和安装包版本"),
        "ios": ("配置签名材料", "编译与测试", "上传构建", "保存构建记录"),
    }
    for platform, source in record["platforms"].items():
        matches = [job for job in jobs if job["id"] == source["job"]
                   and job["name"] == f"{platform} / build"]
        if len(matches) != 1 or matches[0]["conclusion"] != "success":
            raise ValueError(f"{platform} 来源任务未成功")
        steps = {step["name"]: step["conclusion"] for step in matches[0]["steps"]}
        if any(steps.get(name) != "success" for name in required[platform]):
            raise ValueError(f"{platform} 测试、签名或上传证据不完整")
        artifact = api(f"repos/{repository}/actions/artifacts/{source['artifact']}")
        if (artifact["expired"] or artifact["name"] != source["name"]
                or artifact["digest"] != source["digest"]
                or artifact["workflow_run"]["id"] != int(run)):
            raise ValueError(f"{platform} 来源附件不一致或已过期")
        directory = cache / f"retained-{platform}"
        download_artifact(repository, source, directory)
        if platform == "android":
            name = "Agents-Anywhere-latest.apk"
            verify_asset(directory, name)
            if not preflight:
                for filename in (name, f"{name}.sha256"):
                    shutil.copyfile(directory / filename, destination / filename)
        else:
            records = list(directory.rglob("build-record.json"))
            if len(records) != 1:
                raise ValueError("缺少唯一的 iOS 构建记录")
            build = json.loads(records[0].read_text())
            if (build.get("commit") != record["source_commit"]
                    or build.get("release_version") != source["version"]
                    or build.get("package_version") != source["package_version"]
                    or build.get("build") != source["build"]
                    or build.get("upload_requested") is not True):
                raise ValueError("iOS 构建记录与保留版本不一致")
    return record
