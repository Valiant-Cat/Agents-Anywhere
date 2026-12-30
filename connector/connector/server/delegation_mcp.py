"""The Connector-owned MCP bridge exposed to local ACP Agents.

The bridge is a separate stdio process. It receives only the Connector
credential and a parent native-session identifier; it never receives a user
Bearer token or workspace contents.
"""

from __future__ import annotations

import asyncio
import json
import os
import sys
from typing import Any

import httpx
from mcp.server.mcpserver import MCPServer


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"{name} is required")
    return value


server = MCPServer(
    name="agents-anywhere",
    version="1",
    instructions="Delegate bounded work to another registered Agents Anywhere worker.",
)


@server.tool(
    name="agents_anywhere_delegate",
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
    parent = os.environ.get("AA_PARENT_SESSION_ID", "").strip()
    if not parent:
        raise ValueError("parent session is not bound yet; retry after the session is ready")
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
    base = _required("AA_SERVER_URL").rstrip("/")
    auth = f"{_required('AA_CONNECTOR_ID')}:{_required('AA_CONNECTOR_TOKEN')}"
    async with httpx.AsyncClient(timeout=45) as client:
        response = await client.post(
            f"{base}/api/v2/connector/delegation/dispatch",
            headers={"Authorization": f"Connector {auth}"},
            json=payload,
        )
    try:
        body = response.json()
    except ValueError:
        body = {"message": response.text[:500]}
    if response.is_error:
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
