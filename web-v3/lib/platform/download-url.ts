import type { Locale } from "@/lib/i18n"

/** Official download page, used by device registration and Orches help links. */
export const DESKTOP_DOWNLOAD_URL = "https://www.agents-anywhere.com/aa/download"

/** Official Agents Anywhere download page by locale (auto-detects iOS / Android on mobile). */
export function officialDownloadPageUrl(locale: Locale): string {
  return locale === "zh-CN"
    ? DESKTOP_DOWNLOAD_URL
    : "https://www.agents-anywhere.com/aa/en/download"
}

/**
 * The "Mobile" sidebar entry is meant for computer workspaces (Desktop Electron app and
 * desktop browsers) so users can scan to sign in or download the mobile app. Hide it on
 * mobile browsers, touch tablets/PWAs, and inside the native iOS/Android WebView embed.
 */
export function shouldShowMobileConnectNav({
  isMobileWeb,
  isMobileEmbed,
}: {
  isMobileWeb: boolean
  isMobileEmbed: boolean
}): boolean {
  return !isMobileWeb && !isMobileEmbed
}
