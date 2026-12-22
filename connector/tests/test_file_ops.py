from __future__ import annotations

import asyncio
import os
import threading

import pytest

from connector.local.common import MAX_DIR_ENTRIES
from connector.local.file_ops import FileOps


def read_dir(root, path: str):
    return asyncio.run(FileOps().read_dir({"root": str(root), "path": path}))


def test_read_dir_reports_canonical_target_before_directory_fallback(tmp_path) -> None:
    source = tmp_path / "src"
    source.mkdir()
    main_file = source / "main.ts"
    main_file.write_text("export {}\n")

    directory_result = read_dir(tmp_path, "src")
    assert directory_result["targetPath"] == str(source.resolve())
    assert directory_result["targetType"] == "directory"
    assert directory_result["path"] == str(source.resolve())

    file_result = read_dir(tmp_path, "src/main.ts")
    assert file_result["targetPath"] == str(main_file.resolve())
    assert file_result["targetType"] == "file"
    assert file_result["path"] == str(source.resolve())

    missing_target = tmp_path / "missing" / "deep" / "main.ts"
    missing_result = read_dir(tmp_path, "missing/deep/main.ts")
    assert missing_result["targetPath"] == str(missing_target.resolve())
    assert missing_result["targetType"] == "missing"
    assert missing_result["path"] == str(tmp_path.resolve())


def test_read_dir_keeps_the_requested_file_visible_when_its_parent_is_truncated(tmp_path) -> None:
    large_directory = tmp_path / "large"
    large_directory.mkdir()
    for index in range(MAX_DIR_ENTRIES):
        (large_directory / f"a-{index:04d}.txt").touch()
    target = large_directory / "zz-target.txt"
    target.write_text("target\n")

    result = read_dir(tmp_path, "large/zz-target.txt")

    assert result["targetType"] == "file"
    assert result["truncated"] is True
    assert len(result["entries"]) == MAX_DIR_ENTRIES
    assert any(entry["path"] == str(target.resolve()) for entry in result["entries"])


@pytest.mark.skipif(os.name == "nt", reason="symlink creation is not reliably available on Windows CI")
def test_read_dir_reports_final_symlink_target_type_and_path(tmp_path) -> None:
    real_directory = tmp_path / "real" / "docs"
    real_directory.mkdir(parents=True)
    real_file = real_directory / "README.md"
    real_file.write_text("# Docs\n")

    directory_link = tmp_path / "linked-docs"
    directory_link.symlink_to(real_directory, target_is_directory=True)
    directory_result = read_dir(tmp_path, "linked-docs")
    assert directory_result["targetPath"] == str(real_directory.resolve())
    assert directory_result["targetType"] == "directory"
    assert directory_result["path"] == str(real_directory.resolve())

    file_link = tmp_path / "readme-link"
    file_link.symlink_to(real_file)
    file_result = read_dir(tmp_path, "readme-link")
    assert file_result["targetPath"] == str(real_file.resolve())
    assert file_result["targetType"] == "file"
    assert file_result["path"] == str(real_directory.resolve())

    missing_target = tmp_path / "missing-target"
    broken_link = tmp_path / "broken-link"
    broken_link.symlink_to(missing_target)
    broken_result = read_dir(tmp_path, "broken-link")
    assert broken_result["targetPath"] == str(missing_target.resolve())
    assert broken_result["targetType"] == "missing"
    assert broken_result["path"] == str(tmp_path.resolve())


@pytest.mark.parametrize(
    ("method_name", "helper_name", "params"),
    [
        (
            "read_dir",
            "_read_dir",
            {"root": ".", "path": "."},
        ),
        (
            "read_text",
            "_read_text",
            {"root": ".", "path": "notes.txt"},
        ),
        (
            "write_file",
            "_write_file",
            {"root": ".", "path": "written.txt", "content": "new"},
        ),
        (
            "prepare_download",
            "_prepare_download",
            {"root": ".", "path": "notes.txt"},
        ),
    ],
)
def test_file_operations_do_not_block_the_event_loop(
    tmp_path,
    monkeypatch,
    method_name,
    helper_name,
    params,
) -> None:
    (tmp_path / "notes.txt").write_text("existing")

    async def exercise() -> None:
        started = threading.Event()
        release = threading.Event()
        original = getattr(FileOps, helper_name)

        def blocking(self, call_params):
            started.set()
            assert release.wait(timeout=2)
            return original(self, call_params)

        monkeypatch.setattr(FileOps, helper_name, blocking)
        operation = asyncio.create_task(
            getattr(FileOps(), method_name)(
                {**params, "root": str(tmp_path)}
            )
        )

        for _ in range(100):
            if started.is_set():
                break
            await asyncio.sleep(0.005)
        assert started.is_set(), "file operation did not start in a worker thread"

        ticked = asyncio.Event()
        asyncio.get_running_loop().call_soon(ticked.set)
        await asyncio.wait_for(ticked.wait(), timeout=0.5)
        assert not operation.done()

        release.set()
        result = await asyncio.wait_for(operation, timeout=2)
        assert "path" in result

    asyncio.run(exercise())
