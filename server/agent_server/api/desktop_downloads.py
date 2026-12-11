from __future__ import annotations

import re
from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse, RedirectResponse, Response

_INSTALLERS = {
    "mac": "Agents-Anywhere-latest.dmg",
    "windows": "Agents-Anywhere-Setup-latest.exe",
    "android": "Agents-Anywhere-latest.apk",
}


def create_download_router(repository: str | None, directory: str | None = None) -> APIRouter:
    router = APIRouter(prefix="/download", tags=["desktop-downloads"])
    repository = (repository or "").strip()
    if repository and not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("AGENT_SERVER_DOWNLOAD_RELEASE_REPO 必须为 GitHub owner/repo")
    headers = {"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"}
    download_root = Path(directory).expanduser().absolute() if directory and directory.strip() else None

    @router.api_route("/{platform}/latest", methods=["GET", "HEAD"])
    def download_latest(platform: str) -> Response:
        filename = _INSTALLERS.get(platform)
        if filename is None:
            raise HTTPException(status_code=404, detail="not found", headers=headers)
        if download_root is not None:
            # 固定名称白名单；解析实际路径，使本次响应不受 latest 切换影响。
            file = (download_root / "latest" / filename).resolve()
            if not file.is_relative_to(download_root.resolve()) or not file.is_file():
                raise HTTPException(status_code=503, detail="安装包尚未同步", headers=headers)
            return FileResponse(file, filename=filename, media_type="application/octet-stream", headers=headers)
        if not repository:
            raise HTTPException(status_code=404, detail="not found", headers=headers)
        return RedirectResponse(
            f"https://github.com/{repository}/releases/latest/download/{filename}",
            status_code=302,
            headers=headers,
        )

    # 仅开放固定平台入口，查询参数不能改变跳转目标。
    @router.api_route("", methods=["GET", "HEAD"], include_in_schema=False)
    @router.api_route("/{path:path}", methods=["GET", "HEAD"], include_in_schema=False)
    def unknown_download(path: str = "") -> None:
        raise HTTPException(status_code=404, detail="not found", headers=headers)

    return router
