from __future__ import annotations

from pathlib import Path

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from agent_server.api.desktop_downloads import create_download_router


def make_client(
    repository: str | None = "Valiant-Cat/Agents-Anywhere", directory: str | None = None,
) -> TestClient:
    app = FastAPI()
    app.include_router(create_download_router(repository, directory))
    return TestClient(app, follow_redirects=False)


@pytest.mark.parametrize(
    "platform,filename",
    [
        ("mac", "Agents-Anywhere-latest.dmg"),
        ("windows", "Agents-Anywhere-Setup-latest.exe"),
        ("android", "Agents-Anywhere-latest.apk"),
    ],
)
@pytest.mark.parametrize("method", ["GET", "HEAD"])
def test_release_redirect(platform, filename, method) -> None:
    response = make_client().request(
        method,
        f"/download/{platform}/latest?from=update&url=https://example.com",
        headers={"Range": "bytes=0-8"},
    )
    assert response.status_code == 302
    assert response.headers["location"] == (
        f"https://github.com/Valiant-Cat/Agents-Anywhere/releases/latest/download/{filename}"
    )
    assert response.headers["cache-control"] == "no-store"
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.content == b""


@pytest.mark.parametrize("repository", [None, "", "  "])
def test_disabled_downloads(repository) -> None:
    client = make_client(repository)
    for method in (client.get, client.head):
        for platform in ("mac", "windows", "android"):
            assert method(f"/download/{platform}/latest").status_code == 404


@pytest.mark.parametrize(
    "repository",
    ["https://github.com/owner/repo", "owner/repo?next=evil", "../owner/repo", "owner/repo/extra"],
)
def test_invalid_repository(repository) -> None:
    with pytest.raises(ValueError, match="owner/repo"):
        make_client(repository)


def test_custom_repository() -> None:
    response = make_client(" other/repo ").get("/download/mac/latest")
    assert response.headers["location"].startswith("https://github.com/other/repo/releases/")


@pytest.mark.parametrize("method", ["GET", "HEAD"])
def test_unknown_downloads(method) -> None:
    client = make_client()
    for path in ("", "/", "/linux/latest", "/mac/latest.dmg.part"):
        response = client.request(method, f"/download{path}")
        assert response.status_code == 404
        assert response.headers["cache-control"] == "no-store"


def test_download_routes_precede_web_fallback(tmp_path, monkeypatch) -> None:
    from agent_server.app import create_app

    monkeypatch.setenv(
        "AGENT_SERVER_DB_URL",
        "postgresql+asyncpg://unused:unused@127.0.0.1:1/download_test",
    )
    monkeypatch.delenv("AGENT_SERVER_REDIS_URL", raising=False)
    monkeypatch.delenv("AGENT_SERVER_DOWNLOAD_DIR", raising=False)
    monkeypatch.setenv("AGENT_SERVER_STATIC_DIR", str(tmp_path))
    monkeypatch.setenv("AGENT_SERVER_DOWNLOAD_RELEASE_REPO", "Valiant-Cat/Agents-Anywhere")
    (tmp_path / "index.html").write_text("web fallback", encoding="utf-8")
    client = TestClient(create_app(), follow_redirects=False)
    assert client.get("/download/mac/latest").status_code == 302
    assert client.get("/download/android/latest").status_code == 302
    for path in ("", "/", "/linux/latest", "/mac/latest.dmg.part"):
        assert client.get(f"/download{path}").status_code == 404

    directory = tmp_path / "installers"
    (directory / "latest").mkdir(parents=True)
    (directory / "latest" / "Agents-Anywhere-latest.dmg").write_bytes(b"installer")
    monkeypatch.setenv("AGENT_SERVER_DOWNLOAD_DIR", str(directory))
    response = TestClient(create_app()).get("/download/mac/latest")
    assert response.status_code == 200
    assert response.content == b"installer"


@pytest.mark.parametrize(
    "platform,filename",
    [
        ("mac", "Agents-Anywhere-latest.dmg"),
        ("windows", "Agents-Anywhere-Setup-latest.exe"),
        ("android", "Agents-Anywhere-latest.apk"),
    ],
)
def test_local_download(tmp_path: Path, platform: str, filename: str) -> None:
    version = tmp_path / "releases" / "commit"
    version.mkdir(parents=True)
    (version / filename).write_bytes(b"0123456789")
    (tmp_path / "latest").symlink_to("releases/commit")
    client = make_client(directory=str(tmp_path))
    response = client.get(f"/download/{platform}/latest?url=https://example.com")
    assert response.status_code == 200
    assert response.content == b"0123456789"
    assert "location" not in response.headers
    assert response.headers["cache-control"] == "no-store"
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.headers["accept-ranges"] == "bytes"
    assert filename in response.headers["content-disposition"]
    head = client.head(f"/download/{platform}/latest")
    assert head.status_code == 200
    assert head.content == b""
    assert head.headers["content-length"] == "10"
    partial = client.get(
        f"/download/{platform}/latest",
        headers={"Range": "bytes=0-3", "If-Range": response.headers["etag"]},
    )
    assert partial.status_code == 206
    assert partial.content == b"0123"
    assert partial.headers["content-range"] == "bytes 0-3/10"
    stale = client.get(
        f"/download/{platform}/latest",
        headers={"Range": "bytes=0-3", "If-Range": '"old-version"'},
    )
    assert stale.status_code == 200
    assert stale.content == response.content
    assert client.get(
        f"/download/{platform}/latest", headers={"Range": "bytes=20-30"},
    ).status_code == 416
    assert client.get("/download/linux/latest").status_code == 404


@pytest.mark.parametrize("method", ["GET", "HEAD"])
def test_missing_local_download_does_not_redirect(tmp_path: Path, method: str) -> None:
    response = make_client(directory=str(tmp_path)).request(method, "/download/mac/latest")
    assert response.status_code == 503
    assert "location" not in response.headers


def test_local_download_rejects_escaped_symlink(tmp_path: Path) -> None:
    root = tmp_path / "downloads"
    root.mkdir()
    (root / "latest").symlink_to(tmp_path)
    (tmp_path / "Agents-Anywhere-latest.dmg").write_bytes(b"outside")
    response = make_client(directory=str(root)).get("/download/mac/latest")
    assert response.status_code == 503


def test_switch_latest_respects_if_range(tmp_path: Path) -> None:
    filename = "Agents-Anywhere-latest.dmg"
    for version, data in (("old", b"old installer"), ("new", b"new installer contents")):
        directory = tmp_path / version
        directory.mkdir()
        (directory / filename).write_bytes(data)
    latest = tmp_path / "latest"
    latest.symlink_to("old")
    client = make_client(directory=str(tmp_path))
    previous = client.get("/download/mac/latest")
    replacement = tmp_path / "replacement"
    replacement.symlink_to("new")
    replacement.replace(latest)
    response = client.get(
        "/download/mac/latest",
        headers={"Range": "bytes=3-", "If-Range": previous.headers["etag"]},
    )
    assert response.status_code == 200
    assert response.content == b"new installer contents"
