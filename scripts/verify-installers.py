"""校验待发布的三个安装包，拒绝缺失、空文件及校验和不匹配。"""

import hashlib
import sys
from pathlib import Path

INSTALLERS = (
    "Agents-Anywhere-latest.dmg",
    "Agents-Anywhere-Setup-latest.exe",
    "Agents-Anywhere-latest.apk",
)


def verify(directory: Path) -> None:
    for name in INSTALLERS:
        file = directory / name
        checksum = directory / f"{name}.sha256"
        if file.is_symlink() or checksum.is_symlink() or not file.is_file() or file.stat().st_size == 0:
            raise ValueError(f"安装包缺失或无效：{name}")
        fields = checksum.read_text(encoding="utf-8").split()
        if len(fields) != 2 or fields[1].lstrip("*") != name:
            raise ValueError(f"校验文件格式无效：{name}")
        with file.open("rb") as stream:
            digest = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
            actual = digest.hexdigest()
        if actual != fields[0].lower():
            raise ValueError(f"安装包校验失败：{name}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    verify(Path(sys.argv[1]))
    print("三个安装包 SHA-256 校验通过")
