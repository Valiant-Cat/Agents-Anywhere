"""安装包同步前的完整性检查，不依赖网络或数据库。"""

import hashlib
import importlib.util
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location(
    "verify_installers", Path(__file__).resolve().parents[2] / "scripts" / "verify-installers.py",
)
assert spec is not None and spec.loader is not None
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


@pytest.fixture
def installers(tmp_path: Path) -> Path:
    for name in module.INSTALLERS:
        data = f"安装包：{name}".encode()
        (tmp_path / name).write_bytes(data)
        (tmp_path / f"{name}.sha256").write_text(
            f"{hashlib.sha256(data).hexdigest()}  {name}\n", encoding="utf-8",
        )
    return tmp_path


def test_complete_installers(installers: Path) -> None:
    module.verify(installers)


@pytest.mark.parametrize("problem", ["missing", "empty", "hash", "filename", "symlink", "checksum"])
def test_invalid_installers(installers: Path, problem: str) -> None:
    name = module.INSTALLERS[0]
    file = installers / name
    checksum = installers / f"{name}.sha256"
    if problem == "missing":
        file.unlink()
    elif problem == "empty":
        file.write_bytes(b"")
    elif problem == "hash":
        file.write_bytes(b"changed")
    elif problem == "filename":
        checksum.write_text(f"{'0' * 64}  ../other\n")
    elif problem == "symlink":
        target = installers / "other"
        file.rename(target)
        file.symlink_to(target)
    else:
        checksum.unlink()
    with pytest.raises((ValueError, FileNotFoundError)):
        module.verify(installers)
