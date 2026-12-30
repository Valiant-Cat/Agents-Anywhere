# 跨设备工作者发现（预览）

同一 AA 账号可查询已登记的 Codex 和 Claude 工作者，并通过受控接口派发一次任务。派发前会重新检查容量并预留槽位；不会自动重试，也不会把远端输出合并到当前会话。

在设备页的「Agent 设置」中登记工作者。服务端保存登记信息，Connector 只上报正在运行的 Runtime 和 CPU、内存信息，因此保存后不需要重启 Connector；设备离线时也可以先保存，重新上线后自动生效。

```json
{
  "slots": 1,
  "workers": [
    {
      "id": "swift-review",
      "name": "Swift 审查",
      "runtimeId": "codex",
      "runtime": "codex",
      "capabilities": ["swift", "review"],
      "projects": ["ios-app"]
    }
  ]
}
```

上面的 JSON 仅用于说明保存的数据形状，不需要手动创建文件。设备页会从该设备已配置的 Codex 和 Claude Runtime 中选择实例，并填写并发上限、项目键和能力标签。

`runtimeId` 对应本设备的 AA Runtime 实例 ID。一个账号内要关联不同设备上的同一个项目，可在相应设备上统一使用同一个 `projects` 键；键由部署者明确指定，不按项目名称或路径推断。只有已启动的 Runtime 实例会被上报。旧 Connector 仍按原方式运行，不参与发现。

客户端使用 AA 用户身份调用 `GET /api/v2/delegation/workers`，可按 `project` 和重复 `capability` 筛选，也可通过 `minMemoryMiB`、`minCpuIdlePercent` 指定最低资源。`available` 是查询时的估算，不是执行承诺。

实际派发调用 `POST /api/v2/delegation/dispatch`，必须提供目标设备上已有项目的 `targetProjectId`，以及用于幂等的 `clientMessageId`。可选的 `parentSessionId` 用于建立父子会话关系。派发失败不会自动换设备重试，避免重复执行；Connector 超时会标记为「结果未知」，不会自动重发。

每次派发都会生成一个 `delegationId` 并保存生命周期。重复提交同一个 `clientMessageId` 会返回原任务，不会再次创建远端会话。目标会话进入终态后，Server 将状态写入任务记录，并向父会话追加一条受限长度的系统时间线项。客户端可通过 `GET /api/v2/delegation/tasks` 查询任务，使用 `parentSessionId` 过滤。

数据库迁移会在 Server 启动/升级流程中自动执行到 `v2_60`；已保存的设备 Worker 设置无需重启 Connector，设备重新在线后自动生效。这个能力以实时心跳、显式项目键、能力标签和数据库槽位预留为依据，不承诺物理 CPU/RAM 在瞬间绝对稳定。

完整请求、排序、派发和兼容规则见[发现契约](../../contracts/agent-delegation/v1/README.md)。旧 Connector 因没有 v2 遥测不会出现在目录中。

支持 MCP 的 ACP Runtime 会自动获得 `agents-anywhere.delegate` 工具。工具调用由本机 Connector 代理到
`/api/v2/connector/delegation/dispatch`，不会把用户 Bearer token、工作目录或远端 Agent 私有上下文传给目标设备。
