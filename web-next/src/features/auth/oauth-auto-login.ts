const OAUTH_AUTO_LOGIN_KEY = "agents-anywhere.oauth-auto-login"

type StorageLike = Pick<Storage, "getItem" | "setItem" | "removeItem">

export function oauthAutoLoginAttempted(storage: StorageLike): boolean {
  try {
    return storage.getItem(OAUTH_AUTO_LOGIN_KEY) === "1"
  } catch {
    return false
  }
}

export function rememberOAuthAutoLogin(storage: StorageLike): void {
  try {
    storage.setItem(OAUTH_AUTO_LOGIN_KEY, "1")
  } catch {
    // The login screen still works when browser storage is unavailable.
  }
}

export function clearOAuthAutoLogin(storage: StorageLike): void {
  try {
    storage.removeItem(OAUTH_AUTO_LOGIN_KEY)
  } catch {
    // Best effort only.
  }
}
