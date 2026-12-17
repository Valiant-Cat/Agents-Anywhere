#!/usr/bin/env node
/**
 * 将已上传的 TestFlight 构建加入外部测试组，并在需要时提交 Beta App Review。
 *
 * 使用 App Store Connect API，仅依赖 Node.js 内置模块，不引入第三方 CLI。
 */
import crypto from "node:crypto";
import fs from "node:fs";
import { pathToFileURL } from "node:url";

const DEFAULT_API_BASE = "https://api.appstoreconnect.apple.com/v1";
const DEFAULT_TIMEOUT_SECONDS = 90 * 60;
const DEFAULT_INTERVAL_SECONDS = 15;

const AUTO_APPROVED_STATES = new Set([
  "READY_FOR_BETA_TESTING",
  "BETA_APPROVED",
  "IN_BETA_TESTING",
]);

const ACTIVE_SUBMISSION_STATES = new Set([
  "WAITING_FOR_REVIEW",
  "IN_REVIEW",
  "WAITING_FOR_BETA_REVIEW",
  "IN_BETA_REVIEW",
]);

const ACTIVE_EXTERNAL_REVIEW_STATES = new Set([
  "WAITING_FOR_BETA_REVIEW",
  "IN_BETA_REVIEW",
]);

const FAILED_SUBMISSION_STATES = new Set(["REJECTED"]);

const EXTERNAL_FAILURE_STATES = new Set([
  "BETA_REJECTED",
  "MISSING_EXPORT_COMPLIANCE",
  "EXPIRED",
  "NOT_APPLICABLE",
  "PROCESSING_EXCEPTION",
]);

function b64url(value) {
  return Buffer.from(value)
    .toString("base64")
    .replace(/=/g, "")
    .replace(/\+/g, "-")
    .replace(/\//g, "_");
}

function envInteger(name, fallback) {
  const raw = process.env[name]?.trim();
  if (!raw) return fallback;
  if (!/^[1-9]\d*$/.test(raw)) {
    throw new Error(`${name} 必须是正整数`);
  }
  return Number(raw);
}

function requiredEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`缺少配置：${name}`);
  return value;
}

function defaultSleep(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

function apiUrl(pathOrUrl, query, baseUrl = DEFAULT_API_BASE) {
  const url = /^https?:\/\//.test(pathOrUrl)
    ? new URL(pathOrUrl)
    : new URL(`${baseUrl.replace(/\/$/, "")}${pathOrUrl.startsWith("/") ? pathOrUrl : `/${pathOrUrl}`}`);
  for (const [key, value] of Object.entries(query ?? {})) {
    if (value === undefined || value === null) continue;
    if (Array.isArray(value)) {
      for (const item of value) url.searchParams.append(key, String(item));
    } else {
      url.searchParams.append(key, String(value));
    }
  }
  return url;
}

export function createAscToken({
  issuerId,
  keyId,
  privateKey,
  now = Math.floor(Date.now() / 1000),
  lifetimeSeconds = 1_200,
}) {
  if (!issuerId || !keyId || !privateKey) {
    throw new Error("ASC_ISSUER_ID、ASC_KEY_ID 和私钥不能为空");
  }
  const header = { alg: "ES256", kid: keyId, typ: "JWT" };
  const payload = {
    iss: issuerId,
    iat: now,
    exp: now + lifetimeSeconds,
    aud: "appstoreconnect-v1",
  };
  const unsigned = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const signature = crypto.sign(
    "sha256",
    Buffer.from(unsigned, "utf8"),
    { key: privateKey, dsaEncoding: "ieee-p1363" },
  );
  return {
    token: `${unsigned}.${b64url(signature)}`,
    expiresAt: payload.exp,
  };
}

export function createAscClient({
  issuerId,
  keyId,
  privateKey,
  baseUrl = DEFAULT_API_BASE,
  fetchImpl = fetch,
  now = Date.now,
}) {
  let cached = { token: null, expiresAt: 0 };

  function bearer() {
    const current = Math.floor(now() / 1000);
    if (cached.token && cached.expiresAt - 60 > current) return cached.token;
    const created = createAscToken({ issuerId, keyId, privateKey, now: current });
    cached = created;
    return created.token;
  }

  async function request(method, pathOrUrl, { query, body } = {}) {
    const response = await fetchImpl(apiUrl(pathOrUrl, query, baseUrl), {
      method,
      headers: {
        Authorization: `Bearer ${bearer()}`,
        "Content-Type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await response.text();
    let data = null;
    if (text) {
      try {
        data = JSON.parse(text);
      } catch {
        data = { raw: text };
      }
    }
    if (!response.ok) {
      const detail = data?.errors
        ? JSON.stringify(data.errors)
        : String(text).slice(0, 800);
      const error = new Error(`App Store Connect HTTP ${response.status}: ${detail}`);
      error.status = response.status;
      error.payload = data;
      throw error;
    }
    return data;
  }

  return { request };
}

export function selectExternalGroup(groups, selector = "") {
  const external = groups.filter(
    (group) => group?.attributes?.isInternalGroup === false,
  );
  const wanted = selector.trim();
  if (wanted) {
    const match = external.find(
      (group) => group.id === wanted || group.attributes?.name === wanted,
    );
    if (!match) {
      const names = external.map((group) => group.attributes?.name).filter(Boolean);
      throw new Error(
        `未找到 TESTFLIGHT_EXTERNAL_GROUP 指定的外部测试组「${wanted}」；可选：${names.join("、") || "无"}`,
      );
    }
    return match;
  }
  if (external.length === 1) return external[0];
  if (external.length === 0) {
    throw new Error("应用没有可用的 TestFlight 外部测试组");
  }
  const names = external.map((group) => group.attributes?.name).filter(Boolean);
  throw new Error(
    `应用存在多个外部测试组（${names.join("、")}），请设置仓库变量 TESTFLIGHT_EXTERNAL_GROUP`,
  );
}

async function pagedCollection(request, path, query) {
  const data = [];
  const included = [];
  let next = path;
  let nextQuery = query;
  while (next) {
    const response = await request(
      "GET",
      next,
      nextQuery ? { query: nextQuery } : {},
    );
    data.push(...(response?.data ?? []));
    included.push(...(response?.included ?? []));
    next = response?.links?.next ?? null;
    nextQuery = null;
  }
  return { data, included };
}

async function pagedItems(request, path, query) {
  return (await pagedCollection(request, path, query)).data;
}

async function findApp(request, bundleId) {
  const response = await request("GET", "/apps", {
    query: { "filter[bundleId]": bundleId, limit: "10" },
  });
  const app = (response?.data ?? []).find(
    (item) => item.attributes?.bundleId === bundleId,
  );
  if (!app) throw new Error(`App Store Connect 中未找到 Bundle ID：${bundleId}`);
  return app;
}

async function findExternalGroup(request, appId, selector) {
  const groups = await pagedItems(request, "/betaGroups", {
    "filter[app]": appId,
    limit: "200",
  });
  return selectExternalGroup(groups, selector);
}

function includedResource(included, type, id) {
  if (!id) return null;
  return included.find((item) => item.type === type && item.id === id) ?? null;
}

export function nextBuildNumber(builds) {
  let maximum = 0;
  for (const build of builds) {
    const raw = String(build?.attributes?.version ?? "").trim();
    const match = raw.match(/^([1-9]\d{0,3})(?:\.\d{1,2}){0,2}$/);
    if (!match) continue;
    maximum = Math.max(maximum, Number(match[1]));
  }
  if (maximum >= 9999) {
    throw new Error("无法为 TestFlight 分配更大的四位主构建号");
  }
  return `${maximum + 1}.1`;
}

export async function resolveNextBuildNumber({
  request,
  appId,
  marketingVersion,
}) {
  const builds = await pagedItems(request, "/builds", {
    "filter[app]": appId,
    "filter[preReleaseVersion.version]": marketingVersion,
    "fields[builds]": "version",
    limit: "200",
  });
  return nextBuildNumber(builds);
}

async function versionHasApprovedBuild(request, { appId, marketingVersion }) {
  const response = await request("GET", "/builds", {
    query: {
      "filter[app]": appId,
      "filter[preReleaseVersion.version]": marketingVersion,
      include: "preReleaseVersion,betaAppReviewSubmission,buildBetaDetail",
      "fields[preReleaseVersions]": "version",
      "fields[buildBetaDetails]": "externalBuildState",
      "fields[betaAppReviewSubmissions]": "betaReviewState",
      limit: "200",
    },
  });
  const included = response?.included ?? [];
  return (response?.data ?? []).some((build) => {
    if (build.attributes?.expired) return false;
    const versionId = build.relationships?.preReleaseVersion?.data?.id;
    const version = includedResource(
      included,
      "preReleaseVersions",
      versionId,
    )?.attributes?.version;
    if (version !== marketingVersion) return false;
    const submission = includedResource(
      included,
      "betaAppReviewSubmissions",
      build.relationships?.betaAppReviewSubmission?.data?.id,
    );
    const detail = includedResource(
      included,
      "buildBetaDetails",
      build.relationships?.buildBetaDetail?.data?.id,
    );
    return (
      submission?.attributes?.betaReviewState === "APPROVED" ||
      detail?.attributes?.externalBuildState === "IN_BETA_TESTING"
    );
  });
}

async function removeActiveReviewBuilds(
  request,
  { appId, marketingVersion, keepBuildId, log = console.log },
) {
  const { data, included } = await pagedCollection(request, "/builds", {
    "filter[app]": appId,
    "filter[preReleaseVersion.version]": marketingVersion,
    include: "preReleaseVersion,betaAppReviewSubmission,buildBetaDetail,betaGroups",
    "fields[preReleaseVersions]": "version",
    "fields[buildBetaDetails]": "externalBuildState",
    "fields[betaAppReviewSubmissions]": "betaReviewState",
    limit: "200",
  });
  const targets = [];
  for (const build of data) {
    if (build.id === keepBuildId || build.attributes?.expired) continue;
    const versionId = build.relationships?.preReleaseVersion?.data?.id;
    const version = includedResource(
      included,
      "preReleaseVersions",
      versionId,
    )?.attributes?.version;
    if (version !== marketingVersion) continue;
    const submission = includedResource(
      included,
      "betaAppReviewSubmissions",
      build.relationships?.betaAppReviewSubmission?.data?.id,
    );
    const detail = includedResource(
      included,
      "buildBetaDetails",
      build.relationships?.buildBetaDetail?.data?.id,
    );
    const reviewState = submission?.attributes?.betaReviewState ?? null;
    const externalState = detail?.attributes?.externalBuildState ?? null;
    if (
      !ACTIVE_SUBMISSION_STATES.has(reviewState) &&
      !ACTIVE_EXTERNAL_REVIEW_STATES.has(externalState)
    ) {
      continue;
    }
    targets.push({
      id: build.id,
      version: build.attributes?.version,
      reviewState: reviewState ?? externalState,
      groupIds: (build.relationships?.betaGroups?.data ?? []).map(
        (group) => group.id,
      ),
    });
  }

  for (const target of targets) {
    log(
      `移除同版本仍在审核的构建 ${marketingVersion} (${target.version})，状态：${target.reviewState}`,
    );
    if (target.groupIds.length > 0) {
      await request(
        "DELETE",
        `/builds/${encodeURIComponent(target.id)}/relationships/betaGroups`,
        {
          body: {
            data: target.groupIds.map((id) => ({ type: "betaGroups", id })),
          },
        },
      );
    }
    await request("PATCH", `/builds/${encodeURIComponent(target.id)}`, {
      body: {
        data: {
          type: "builds",
          id: target.id,
          attributes: { expired: true },
        },
      },
    });
  }
  return targets.length;
}

async function findBuild(request, { appId, marketingVersion, buildNumber }) {
  const response = await request("GET", "/builds", {
    query: {
      "filter[app]": appId,
      "filter[preReleaseVersion.version]": marketingVersion,
      "filter[version]": buildNumber,
      include: "preReleaseVersion,betaAppReviewSubmission,buildBetaDetail,betaGroups",
      "fields[preReleaseVersions]": "version",
      "fields[buildBetaDetails]": "externalBuildState,internalBuildState",
      "fields[betaAppReviewSubmissions]": "betaReviewState,submittedDate",
      "fields[betaGroups]": "name,isInternalGroup",
      limit: "10",
    },
  });
  const included = response?.included ?? [];
  const builds = (response?.data ?? []).filter((build) => {
    const versionId = build.relationships?.preReleaseVersion?.data?.id;
    const includedVersion = includedResource(
      included,
      "preReleaseVersions",
      versionId,
    )?.attributes?.version;
    return !build.attributes?.expired && includedVersion === marketingVersion;
  });
  if (builds.length > 1) {
    throw new Error(
      `找到多个同版本构建：${marketingVersion} (${buildNumber})`,
    );
  }
  const build = builds[0];
  if (!build) return null;

  const submission = includedResource(
    included,
    "betaAppReviewSubmissions",
    build.relationships?.betaAppReviewSubmission?.data?.id,
  );
  let detail = includedResource(
    included,
    "buildBetaDetails",
    build.relationships?.buildBetaDetail?.data?.id,
  );
  if (!detail && build.attributes?.processingState === "VALID") {
    try {
      detail =
        (
          await request(
            "GET",
            `/builds/${encodeURIComponent(build.id)}/buildBetaDetail`,
          )
        )?.data ?? null;
    } catch (error) {
      if (error?.status !== 404) throw error;
    }
  }
  const groups = build.relationships?.betaGroups?.data ?? [];
  return {
    id: build.id,
    version: build.attributes?.version,
    processingState: build.attributes?.processingState,
    expired: build.attributes?.expired === true,
    usesNonExemptEncryption: build.attributes?.usesNonExemptEncryption,
    hasBetaDetail: Boolean(
      build.relationships?.buildBetaDetail?.data || detail,
    ),
    externalState: detail?.attributes?.externalBuildState ?? null,
    internalState: detail?.attributes?.internalBuildState ?? null,
    groupIds: groups.map((group) => group.id),
    submission,
  };
}

async function waitForProcessedBuild({
  request,
  appId,
  marketingVersion,
  buildNumber,
  deadline,
  intervalMs,
  now,
  sleep,
  log,
}) {
  let lastState = null;
  while (true) {
    const build = await findBuild(request, {
      appId,
      marketingVersion,
      buildNumber,
    });
    if (build) {
      if (build.expired) {
        throw new Error(`构建 ${marketingVersion} (${buildNumber}) 已过期`);
      }
      const processingState = build.processingState;
      if (processingState === "FAILED" || processingState === "INVALID") {
        throw new Error(
          `构建 ${marketingVersion} (${buildNumber}) 处理失败：${processingState}`,
        );
      }
      if (processingState === "VALID" && build.hasBetaDetail) return build;
      lastState =
        processingState === "VALID"
          ? "初始化 TestFlight"
          : processingState;
    }
    if (now() >= deadline) {
      throw new Error(
        `构建 ${marketingVersion} (${buildNumber}) 未在限定时间内处理完成，最后状态：${lastState ?? "尚未出现"}`,
      );
    }
    log(
      `等待构建 ${marketingVersion} (${buildNumber}) 处理，当前状态：${lastState ?? "尚未出现"}`,
    );
    await sleep(intervalMs);
  }
}

async function addBuildToGroup(request, groupId, build) {
  if (build.groupIds.includes(groupId)) return false;
  await request(
    "POST",
    `/betaGroups/${encodeURIComponent(groupId)}/relationships/builds`,
    { body: { data: [{ type: "builds", id: build.id }] } },
  );
  return true;
}

async function submitForBetaReview(request, buildId) {
  const response = await request("POST", "/betaAppReviewSubmissions", {
    body: {
      data: {
        type: "betaAppReviewSubmissions",
        relationships: {
          build: { data: { type: "builds", id: buildId } },
        },
      },
    },
  });
  return response?.data ?? null;
}

export async function ensureExternalTesting({
  request,
  appId,
  marketingVersion,
  buildNumber,
  group,
  timeoutMs = DEFAULT_TIMEOUT_SECONDS * 1000,
  intervalMs = DEFAULT_INTERVAL_SECONDS * 1000,
  now = Date.now,
  sleep = defaultSleep,
  log = console.log,
}) {
  const deadline = now() + timeoutMs;
  let build = await waitForProcessedBuild({
    request,
    appId,
    marketingVersion,
    buildNumber,
    deadline,
    intervalMs,
    now,
    sleep,
    log,
  });
  const approvedVersion = await versionHasApprovedBuild(request, {
    appId,
    marketingVersion,
  });
  if (approvedVersion) {
    await removeActiveReviewBuilds(request, {
      appId,
      marketingVersion,
      keepBuildId: build.id,
      log,
    });
  }
  const addedToGroup = await addBuildToGroup(request, group.id, build);
  let submittedThisRun = false;

  while (true) {
    build =
      (await findBuild(request, { appId, marketingVersion, buildNumber })) ??
      build;
    const reviewState =
      build.submission?.attributes?.betaReviewState ?? null;
    if (
      EXTERNAL_FAILURE_STATES.has(build.externalState) ||
      FAILED_SUBMISSION_STATES.has(reviewState)
    ) {
      throw new Error(
        `构建 ${marketingVersion} (${buildNumber}) 无法进入外部测试：${reviewState ?? build.externalState}`,
      );
    }

    if (
      reviewState === "APPROVED" ||
      AUTO_APPROVED_STATES.has(build.externalState)
    ) {
      return {
        status: submittedThisRun
          ? "submitted_and_approved"
          : addedToGroup
            ? "attached_existing_review"
            : "already_external",
        buildId: build.id,
        groupId: group.id,
        reviewState,
        externalState: build.externalState,
      };
    }

    const reviewInProgress =
      build.submission ||
      submittedThisRun ||
      ACTIVE_SUBMISSION_STATES.has(reviewState) ||
      ACTIVE_EXTERNAL_REVIEW_STATES.has(build.externalState);
    if (reviewInProgress) {
      if (!approvedVersion) {
        return {
          status: addedToGroup ? "attached_existing_review" : "already_external",
          buildId: build.id,
          groupId: group.id,
          reviewState: reviewState ?? "UNKNOWN",
          externalState: build.externalState,
        };
      }
      if (now() >= deadline) {
        throw new Error(
          `已审核版本 ${marketingVersion} 提交后未在限定时间内自动放行构建 (${buildNumber})，当前状态：${reviewState ?? build.externalState ?? "unknown"}`,
        );
      }
      log(
        `等待已审核版本 ${marketingVersion} 自动放行构建 (${buildNumber})，当前状态：${reviewState ?? build.externalState ?? "unknown"}`,
      );
      await sleep(intervalMs);
      continue;
    }

    if (
      build.externalState === "READY_FOR_BETA_SUBMISSION" &&
      !submittedThisRun
    ) {
      const submission = await submitForBetaReview(request, build.id);
      submittedThisRun = true;
      if (!approvedVersion) {
        return {
          status: "submitted",
          buildId: build.id,
          groupId: group.id,
          submissionId: submission?.id ?? null,
          reviewState:
            submission?.attributes?.betaReviewState ?? "WAITING_FOR_REVIEW",
          externalState: build.externalState,
        };
      }
      log(
        `已提交构建 ${marketingVersion} (${buildNumber})，等待 Apple 自动放行`,
      );
      await sleep(intervalMs);
      continue;
    }

    if (now() >= deadline) {
      throw new Error(
        `构建 ${marketingVersion} (${buildNumber}) 未进入可提交状态，当前状态：${build.externalState ?? "unknown"}`,
      );
    }
    log(
      `等待构建 ${marketingVersion} (${buildNumber}) 进入外部测试状态，当前状态：${build.externalState ?? "unknown"}`,
    );
    await sleep(intervalMs);
  }
}

async function main() {
  const privateKey =
    process.env.ASC_PRIVATE_KEY?.trim() ||
    fs.readFileSync(requiredEnv("ASC_PRIVATE_KEY_PATH"), "utf8");
  const APIBase = process.env.ASC_BASE_URL || DEFAULT_API_BASE;
  const client = createAscClient({
    issuerId: requiredEnv("ASC_ISSUER_ID"),
    keyId: requiredEnv("ASC_KEY_ID"),
    privateKey,
    baseUrl: APIBase,
  });
  const app = await findApp(client.request, requiredEnv("IOS_BUNDLE_ID"));
  const marketingVersion = requiredEnv("IOS_MARKETING_VERSION");
  if (process.argv.includes("--next-build-number")) {
    console.log(
      await resolveNextBuildNumber({
        request: client.request,
        appId: app.id,
        marketingVersion,
      }),
    );
    return;
  }
  const group = await findExternalGroup(
    client.request,
    app.id,
    process.env.TESTFLIGHT_EXTERNAL_GROUP || "",
  );
  const buildNumber = requiredEnv("IOS_BUILD_NUMBER");
  const result = await ensureExternalTesting({
    request: client.request,
    appId: app.id,
    marketingVersion,
    buildNumber,
    group,
    timeoutMs: envInteger(
      "TESTFLIGHT_POLL_TIMEOUT_SECONDS",
      DEFAULT_TIMEOUT_SECONDS,
    ) * 1000,
    intervalMs: envInteger(
      "TESTFLIGHT_POLL_INTERVAL_SECONDS",
      DEFAULT_INTERVAL_SECONDS,
    ) * 1000,
  });
  console.log(
    JSON.stringify(
      {
        ...result,
        appId: app.id,
        groupName: group.attributes?.name,
        marketingVersion,
        buildNumber,
      },
      null,
      2,
    ),
  );
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    console.error(
      `[testflight-promote] ${error instanceof Error ? error.message : String(error)}`,
    );
    process.exitCode = 1;
  });
}
