import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"

for (const path of [
  "../src/components/pages/device-page.tsx",
  "../../desktop-workbench/renderer/src/components/pages/device-page.tsx",
]) {
  test(`${path}: device runtime lists share an exclusive selector`, () => {
    const source = readFileSync(new URL(path, import.meta.url), "utf8")
    assert.match(source, /const \[runtimeTab, setRuntimeTab\] = React\.useState\("configured"\)/)
    assert.match(source, /<ToggleGroup type="single" value=\{runtimeTab\}/)
    assert.match(source, /<ToggleGroupItem value="configured">/)
    assert.match(source, /<ToggleGroupItem value="available">/)
    assert.match(source, /hidden=\{runtimeTab !== "configured"\}/)
    assert.match(source, /hidden=\{runtimeTab !== "available"\}/)
  })
}
