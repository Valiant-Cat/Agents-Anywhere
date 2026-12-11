import assert from "node:assert/strict";
import childProcess from "node:child_process";
import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import test, { type TestContext } from "node:test";
import { readShellEnvironment } from "./shell-environment";

function usePlatform(t: TestContext, platform: NodeJS.Platform): void {
  const descriptor = Object.getOwnPropertyDescriptor(process, "platform")!;
  Object.defineProperty(process, "platform", { ...descriptor, value: platform });
  t.after(() => Object.defineProperty(process, "platform", descriptor));
}

test("macOS 启动继承环境，不运行任何 shell 或用户配置", async (t) => {
  usePlatform(t, "darwin");
  const spawn = t.mock.method(childProcess, "spawn", () => {
    throw new Error("macOS 启动不得执行 shell");
  });
  const environment = await readShellEnvironment();
  assert.equal(Object.keys(environment).length, Object.keys(process.env).length);
  assert.ok(Object.keys(process.env).every((key) => environment[key] === process.env[key]),
    "继承的环境变量应保持一致");
  assert.notEqual(environment, process.env);
  assert.equal(spawn.mock.callCount(), 0);
});

test("macOS 保留显式继承的工具路径和运行时变量且不修改进程环境", async (t) => {
  usePlatform(t, "darwin");
  const originalPath = process.env.PATH;
  const originalHome = process.env.CODEX_HOME;
  t.after(() => {
    if (originalPath === undefined) delete process.env.PATH;
    else process.env.PATH = originalPath;
    if (originalHome === undefined) delete process.env.CODEX_HOME;
    else process.env.CODEX_HOME = originalHome;
  });
  process.env.PATH = "/custom/bin:/usr/bin:/bin";
  process.env.CODEX_HOME = "/custom/codex";
  const environment = await readShellEnvironment();
  assert.equal(environment.PATH, process.env.PATH);
  assert.equal(environment.CODEX_HOME, process.env.CODEX_HOME);
  environment.PATH = "/changed";
  assert.equal(process.env.PATH, "/custom/bin:/usr/bin:/bin");
});

for (const platform of ["linux", "win32"] as const) {
  test(`${platform} 保留原有环境读取方式`, async (t) => {
    usePlatform(t, platform);
    const spawn = t.mock.method(childProcess, "spawn", () => {
      const child = new EventEmitter() as EventEmitter & {
        stdout: PassThrough;
        kill: () => void;
      };
      child.stdout = new PassThrough();
      child.kill = () => {};
      queueMicrotask(() => {
        child.stdout.write(platform === "win32"
          ? JSON.stringify([{ Name: "PATH", Value: "custom" }])
          : "PATH=custom\nTOKEN=with=equals\n");
        child.emit("exit", 0);
      });
      return child;
    });
    const environment = await readShellEnvironment();
    assert.equal(environment.PATH, "custom");
    assert.equal(spawn.mock.callCount(), 1);
    const [executable, args] = spawn.mock.calls[0].arguments as unknown as [string, string[]];
    if (platform === "win32") {
      assert.equal(executable, "powershell.exe");
      assert.ok(args.includes("-NoProfile"));
    } else {
      assert.equal(executable, process.env.SHELL || "/bin/zsh");
      assert.deepEqual(args, ["-lic", "env"]);
      assert.equal(environment.TOKEN, "with=equals");
    }
  });
}
