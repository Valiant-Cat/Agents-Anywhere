import assert from "node:assert/strict"
import test from "node:test"
import { readFileSync } from "node:fs"
import { setTimeout as delay } from "node:timers/promises"
import { JSDOM } from "jsdom"
import { registerSource } from "./helpers/onboarding-source.mjs"

const dom = new JSDOM("<!doctype html><html><body></body></html>", {
  url: "https://app.example.test/",
  pretendToBeVisual: true,
})
for (const name of ["window", "document", "navigator", "HTMLElement", "Element", "Node", "Event", "MutationObserver"]) {
  Object.defineProperty(globalThis, name, { configurable: true, value: dom.window[name] })
}
globalThis.IS_REACT_ACT_ENVIRONMENT = true

const { createElement: h, act } = await import("react")
const { createRoot } = await import("react-dom/client")
const { NextIntlClientProvider } = await import("next-intl")
const hooks = registerSource()
const { AuthProvider, useAuth } = await import("../src/components/auth/auth-context.tsx")
const { authApi } = await import("../src/features/auth/api.ts")
hooks.deregister()

const messages = JSON.parse(readFileSync(new URL("../messages/zh-CN.json", import.meta.url), "utf8"))
const account = {
  userId: "member-1",
  email: "member@example.test",
  displayName: "Member",
  emailVerified: false,
  role: "member",
  disabled: false,
  avatar: null,
  serverTime: "2026-12-01T00:00:00Z",
}

async function until(check) {
  for (let count = 0; count < 100; count++) {
    if (check()) return
    await act(async () => { await delay(10) })
  }
  assert.fail("Expected authentication state did not arrive")
}

test("a new unified identity creates and signs in the default local account without confirmation", async (t) => {
  window.localStorage.clear()
  window.sessionStorage.clear()
  window.history.replaceState(
    {},
    "",
    "/?oauth_status=needs_registration&oauth_pending=pending-token&oauth_email=member%40example.test&oauth_display_name=Member#/",
  )
  t.mock.method(authApi, "config", async () => ({
    needsBootstrap: false,
    emailVerificationRequired: false,
    registrationOpen: false,
    oauthRegistrationOpen: true,
    oauthEnabled: true,
    oauthProviderLabel: "侠猫统一身份",
    passwordResetEnabled: false,
    setupTokenExpiresAt: null,
    serverTime: "2026-12-01T00:00:00Z",
  }))
  const finalize = t.mock.method(authApi, "finalizeOAuth", async () => ({
    auth: {
      ...account,
      accessToken: "member-session",
      tokenType: "bearer",
      serverTime: "2026-12-01T00:00:00Z",
    },
    serverTime: "2026-12-01T00:00:00Z",
  }))
  t.mock.method(authApi, "me", async () => account)

  let auth
  function Capture() {
    auth = useAuth()
    return null
  }
  const host = document.createElement("div")
  document.body.append(host)
  const root = createRoot(host)
  await act(async () => root.render(
    h(NextIntlClientProvider, { locale: "zh-CN", messages, timeZone: "Asia/Shanghai" },
      h(AuthProvider, null, h(Capture))),
  ))
  t.after(async () => {
    await act(async () => root.unmount())
    host.remove()
  })

  await until(() => auth.screen === "app" && finalize.mock.callCount() === 1)
  assert.deepEqual(finalize.mock.calls[0].arguments[0], {
    pendingToken: "pending-token",
    email: "member@example.test",
    displayName: "Member",
  })
  assert.equal(auth.isAuthenticated, true)
  assert.equal(auth.oauthPending, null)
  assert.equal(auth.loading, false)
  assert.equal(JSON.parse(window.localStorage.getItem("aa.session.v1")).accessToken, "member-session")
})
