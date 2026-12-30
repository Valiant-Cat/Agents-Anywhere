"""The Connector-owned MCP bridge exposed to local ACP Agents.

The bridge is a separate stdio process. It receives only the Connector
credential and a parent native-session identifier; it never receives a user
Bearer token or workspace contents.
"""

from __future__ import annotations

import asyncio
import json
import os
from typing import Any

from mcp.server.mcpserver import MCPServer


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"{name} is required")
    return value


def _parent_session() -> str:
    path = os.environ.get("AA_PARENT_SESSION_FILE", "").strip()
    if not path:
        raise RuntimeError("parent session is not bound yet; retry after the session is ready")
    try:
        with open(path, encoding="utf-8") as handle:
            value = handle.read().strip()
    except OSError as exc:
        raise RuntimeError("parent session is not bound yet; retry after the session is ready") from exc
    if not value:
        raise RuntimeError("parent session is not bound yet; retry after the session is ready")
    return value


server = MCPServer(
    name="agents-anywhere",
    version="1",
    instructions="Delegate bounded work to another registered Agents Anywhere worker.",
)


@server.tool(
    name="delegate",
    description=(
        "Delegate one bounded task to an eligible Agents Anywhere worker. "
        "Use explicit project and capabilities; do not include secrets or local paths."
    ),
    structured_output=False,
)
async def delegate(
    project: str,
    capabilities: list[str],
    targetProjectId: str,
    content: str,
    title: str | None = None,
    clientMessageId: str | None = None,
) -> str:
    if not project or not targetProjectId or not content:
        raise ValueError("project, targetProjectId and content are required")
    if len(capabilities) > 64 or any(not isinstance(item, str) or not item for item in capabilities):
        raise ValueError("capabilities must contain at most 64 non-empty labels")
    parent = _parent_session()
    payload: dict[str, Any] = {
        "project": project,
        "capabilities": capabilities,
        "targetProjectId": targetProjectId,
        "content": content,
        "clientMessageId": clientMessageId or f"mcp-{os.urandom(16).hex()}",
        "parentSessionId": parent,
    }
    if title:
        payload["title"] = title
    host, port = _required("AA_DELEGATION_URL").split(":", 1)
    reader, writer = await asyncio.open_connection(host, int(port))
    writer.write(json.dumps({
        "secret": _required("AA_DELEGATION_SECRET"), "payload": payload,
    }).encode() + b"\n")
    await writer.drain()
    response = json.loads(await reader.readline())
    writer.close()
    await writer.wait_closed()
    status = int(response.get("status", 500))
    body = response.get("body") or {}
    if status >= 400:
        raise RuntimeError(json.dumps(body, ensure_ascii=False))
    return json.dumps(
        {
            "delegationId": body.get("delegationId"),
            "status": body.get("status"),
            "worker": body.get("worker"),
            "childSessionId": (body.get("session") or {}).get("id"),
            "connectorResult": body.get("connectorResult"),
        },
        ensure_ascii=False,
    )


def main() -> None:
    asyncio.run(server.run_stdio_async())


if __name__ == "__main__":
    main()
