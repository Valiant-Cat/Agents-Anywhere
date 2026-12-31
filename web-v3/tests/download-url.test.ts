import { describe, expect, it } from "vitest"

import { DESKTOP_DOWNLOAD_URL } from "@/lib/platform/download-url"
import {
  DSH_DOWNLOAD_MAC_URL,
  DSH_DOWNLOAD_WINDOWS_URL,
  DSH_WEBSITE_URL,
} from "@/lib/workbench/dsh-download"

describe("Desktop download fallback URL (P2-8)", () => {
  it("points the Desktop download link at the official download page", () => {
    expect(DESKTOP_DOWNLOAD_URL).toBe("https://www.agents-anywhere.com/aa/download")
  })

  it("keeps DSH official download URLs intact", () => {
    expect(DSH_WEBSITE_URL).toBe("https://dshdesktop.cn")
    expect(DSH_DOWNLOAD_MAC_URL).toContain("dshdesktop.cn")
    expect(DSH_DOWNLOAD_WINDOWS_URL).toContain("dshdesktop.cn")
  })
})
