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
            raise ValueError(f"installer missing or invalid: {name}")
        fields = checksum.read_text(encoding="utf-8").split()
        if len(fields) != 2 or fields[1].lstrip("*") != name:
            raise ValueError(f"checksum file is invalid: {name}")
        with file.open("rb") as stream:
            digest = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
            actual = digest.hexdigest()
        if actual != fields[0].lower():
            raise ValueError(f"installer checksum mismatch: {name}")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
    print("All installer SHA-256 checks passed")
