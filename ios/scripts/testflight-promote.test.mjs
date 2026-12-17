import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

import {
  createAscToken,
  ensureExternalTesting,
  nextBuildNumber,
  resolveNextBuildNumber,
  selectExternalGroup,
} from "./testflight-promote.mjs";

function buildResponse({
  processingState = "VALID",
  externalState = "READY_FOR_BETA_SUBMISSION",
  groupIds = [],
  submission = null,
  hasBetaDetail = true,
}) {
  return {
    data: [
      {
        type: "builds",
        id: "build-1",
        attributes: {
          version: "37.1",
          expired: false,
          processingState,
          usesNonExemptEncryption: false,
        },
        relationships: {
          preReleaseVersion: {
            data: { type: "preReleaseVersions", id: "pre-1" },
          },
          betaGroups: {
            data: groupIds.map((id) => ({ type: "betaGroups", id })),
          },
          betaAppReviewSubmission: {
            data: submission
              ? { type: "betaAppReviewSubmissions", id: submission.id }
              : null,
          },
          buildBetaDetail: {
            data: hasBetaDetail
              ? { type: "buildBetaDetails", id: "detail-1" }
              : null,
          },
        },
      },
    ],
    included: [
      {
        type: "preReleaseVersions",
        id: "pre-1",
        attributes: { version: "2.2.10016" },
      },
      ...(hasBetaDetail
        ? [
            {
              type: "buildBetaDetails",
              id: "detail-1",
              attributes: { externalBuildState: externalState },
            },
          ]
        : []),
      ...groupIds.map((id) => ({
        type: "betaGroups",
        id,
        attributes: { name: "外部测试", isInternalGroup: false },
      })),
      ...(submission
        ? [
            {
              type: "betaAppReviewSubmissions",
              id: submission.id,
              attributes: {
                betaReviewState: submission.state,
                submittedDate: "2026-12-15T01:00:00Z",
              },
            },
          ]
        : []),
    ],
  };
}

function approvedVersionResponse() {
  return {
    data: [
      {
        type: "builds",
        id: "build-approved",
        attributes: {
          version: "29.1",
          expired: false,
          processingState: "VALID",
        },
        relationships: {
          preReleaseVersion: {
            data: { type: "preReleaseVersions", id: "pre-1" },
          },
          betaAppReviewSubmission: {
            data: { type: "betaAppReviewSubmissions", id: "submission-old" },
          },
          buildBetaDetail: {
            data: { type: "buildBetaDetails", id: "detail-old" },
          },
        },
      },
    ],
    included: [
      {
        type: "preReleaseVersions",
        id: "pre-1",
        attributes: { version: "2.2.10016" },
      },
      {
        type: "betaAppReviewSubmissions",
        id: "submission-old",
        attributes: { betaReviewState: "APPROVED" },
      },
      {
        type: "buildBetaDetails",
        id: "detail-old",
        attributes: { externalBuildState: "IN_BETA_TESTING" },
      },
    ],
  };
}

test("createAscToken signs a verifiable ES256 JWT", () => {
  const { privateKey, publicKey } = crypto.generateKeyPairSync("ec", {
    namedCurve: "P-256",
  });
  const privatePem = privateKey.export({ type: "pkcs8", format: "pem" });
  const created = createAscToken({
    issuerId: "issuer-1",
    keyId: "key-1",
    privateKey: privatePem,
    now: 1_700_000_000,
  });
  const [header, payload, signature] = created.token.split(".");
  assert.deepEqual(JSON.parse(Buffer.from(header, "base64url")), {
    alg: "ES256",
    kid: "key-1",
    typ: "JWT",
  });
  assert.deepEqual(JSON.parse(Buffer.from(payload, "base64url")), {
    iss: "issuer-1",
    iat: 1_700_000_000,
    exp: 1_700_001_200,
    aud: "appstoreconnect-v1",
  });
  assert.equal(
    crypto.verify(
      "sha256",
      Buffer.from(`${header}.${payload}`),
      { key: publicKey, dsaEncoding: "ieee-p1363" },
      Buffer.from(signature, "base64url"),
    ),
    true,
  );
});

test("selectExternalGroup supports selector and rejects ambiguous groups", () => {
  const groups = [
    {
      id: "internal",
      attributes: { name: "内部测试", isInternalGroup: true },
    },
    {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    {
      id: "external-2",
      attributes: { name: "公开测试", isInternalGroup: false },
    },
  ];
  assert.equal(selectExternalGroup(groups, "外部测试").id, "external-1");
  assert.equal(selectExternalGroup(groups, "external-2").id, "external-2");
  assert.throws(
    () => selectExternalGroup(groups),
    /多个外部测试组/,
  );
  assert.throws(
    () => selectExternalGroup(groups, "不存在"),
    /未找到/,
  );
});

test("nextBuildNumber increments beyond existing builds for the same version", () => {
  const builds = ["29.1", "28.9", "13.2", "invalid", ""].map((version) => ({
    attributes: { version },
  }));
  assert.equal(nextBuildNumber(builds), "30.1");
  assert.equal(nextBuildNumber([]), "1.1");
  assert.throws(
    () => nextBuildNumber([{ attributes: { version: "9999.1" } }]),
    /四位主构建号/,
  );
});

test("resolveNextBuildNumber reads every page for the TestFlight version", async () => {
  const calls = [];
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, query: options.query });
    if (calls.length === 1) {
      return {
        data: [{ attributes: { version: "29.1" } }],
        links: { next: "https://next.example/builds?page=2" },
      };
    }
    return {
      data: [{ attributes: { version: "30.1" } }],
      links: {},
    };
  };

  assert.equal(
    await resolveNextBuildNumber({
      request,
      appId: "app-1",
      marketingVersion: "2.2.10016",
    }),
    "31.1",
  );
  assert.equal(calls.length, 2);
  assert.equal(
    calls[0].query["filter[preReleaseVersion.version]"],
    "2.2.10016",
  );
  assert.equal(calls[1].path, "https://next.example/builds?page=2");
});

test("ensureExternalTesting attaches and submits a processed build", async () => {
  const calls = [];
  let buildReads = 0;
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, body: options.body, query: options.query });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) {
        return { data: [], included: [] };
      }
      buildReads += 1;
      return buildResponse({
        externalState: "READY_FOR_BETA_SUBMISSION",
        groupIds: buildReads === 1 ? [] : ["external-1"],
      });
    }
    if (
      method === "POST" &&
      path === "/betaGroups/external-1/relationships/builds"
    ) {
      return null;
    }
    if (method === "POST" && path === "/betaAppReviewSubmissions") {
      return {
        data: {
          type: "betaAppReviewSubmissions",
          id: "submission-1",
          attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
        },
      };
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  const result = await ensureExternalTesting({
    request,
    appId: "app-1",
    marketingVersion: "2.2.10016",
    buildNumber: "37.1",
    group: {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    timeoutMs: 10_000,
    intervalMs: 1,
    sleep: async () => {},
    log: () => {},
  });

  assert.equal(result.status, "submitted");
  assert.equal(result.reviewState, "WAITING_FOR_REVIEW");
  const buildRequest = calls.find(
    (call) => call.method === "GET" && call.path === "/builds",
  );
  assert.equal(
    buildRequest.query["filter[preReleaseVersion.version]"],
    "2.2.10016",
  );
  assert.equal(buildRequest.query["filter[version]"], "37.1");
  assert.ok(
    calls.some(
      (call) =>
        call.method === "POST" &&
        call.path === "/betaGroups/external-1/relationships/builds" &&
        call.body?.data?.[0]?.id === "build-1",
    ),
  );
  assert.ok(
    calls.some(
      (call) =>
        call.method === "POST" &&
        call.path === "/betaAppReviewSubmissions" &&
        call.body?.data?.relationships?.build?.data?.id === "build-1",
    ),
  );
});

test("ensureExternalTesting hydrates TestFlight detail before attaching", async () => {
  const calls = [];
  let buildReads = 0;
  let detailReads = 0;
  let attached = false;
  let submitted = false;
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, body: options.body, query: options.query });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) return approvedVersionResponse();
      buildReads += 1;
      if (buildReads === 1) {
        return buildResponse({ processingState: "VALID", hasBetaDetail: false });
      }
      return buildResponse({
        hasBetaDetail: false,
        externalState: submitted
          ? "IN_BETA_TESTING"
          : "READY_FOR_BETA_SUBMISSION",
        groupIds: attached ? ["external-1"] : [],
        submission: submitted
          ? { id: "submission-delayed", state: "APPROVED" }
          : null,
      });
    }
    if (
      method === "GET" &&
      path === "/builds/build-1/buildBetaDetail"
    ) {
      detailReads += 1;
      if (detailReads === 1) {
        throw Object.assign(new Error("TestFlight detail not initialized"), {
          status: 404,
        });
      }
      return {
        data: {
          type: "buildBetaDetails",
          id: "detail-1",
          attributes: {
            externalBuildState: submitted
              ? "IN_BETA_TESTING"
              : "READY_FOR_BETA_SUBMISSION",
          },
        },
      };
    }
    if (
      method === "POST" &&
      path === "/betaGroups/external-1/relationships/builds"
    ) {
      attached = true;
      return null;
    }
    if (method === "POST" && path === "/betaAppReviewSubmissions") {
      submitted = true;
      return {
        data: {
          type: "betaAppReviewSubmissions",
          id: "submission-delayed",
          attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
        },
      };
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  const result = await ensureExternalTesting({
    request,
    appId: "app-1",
    marketingVersion: "2.2.10016",
    buildNumber: "37.1",
    group: {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    timeoutMs: 10_000,
    intervalMs: 1,
    sleep: async () => {},
    log: () => {},
  });

  assert.equal(result.status, "submitted_and_approved");
  const buildReadCalls = calls.filter(
    (call) => call.method === "GET" && call.path === "/builds" && call.query?.["filter[version]"],
  );
  assert.equal(buildReadCalls.length, 4);
  const attachIndex = calls.findIndex(
    (call) =>
      call.method === "POST" &&
      call.path === "/betaGroups/external-1/relationships/builds",
  );
  assert.ok(attachIndex > calls.indexOf(buildReadCalls[1]));
});

test("ensureExternalTesting is idempotent for a live external build", async () => {
  const calls = [];
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, query: options.query });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) return approvedVersionResponse();
      return buildResponse({
        externalState: "IN_BETA_TESTING",
        groupIds: ["external-1"],
        submission: { id: "submission-1", state: "APPROVED" },
      });
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  const result = await ensureExternalTesting({
    request,
    appId: "app-1",
    marketingVersion: "2.2.10016",
    buildNumber: "37.1",
    group: {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    timeoutMs: 10_000,
    intervalMs: 1,
    sleep: async () => {},
    log: () => {},
  });

  assert.equal(result.status, "already_external");
  assert.equal(result.reviewState, "APPROVED");
  assert.equal(calls.some((call) => call.method === "POST"), false);
});

test("ensureExternalTesting reuses an approved TestFlight release line", async () => {
  const calls = [];
  let buildReads = 0;
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, body: options.body });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) return approvedVersionResponse();
      buildReads += 1;
      if (buildReads === 1) {
        return buildResponse({
          externalState: "READY_FOR_BETA_SUBMISSION",
          groupIds: [],
        });
      }
      if (buildReads === 2) {
        return buildResponse({
          externalState: "READY_FOR_BETA_SUBMISSION",
          groupIds: ["external-1"],
        });
      }
      if (buildReads === 3) {
        return buildResponse({
          externalState: "WAITING_FOR_BETA_REVIEW",
          groupIds: ["external-1"],
          submission: {
            id: "submission-auto",
            state: "WAITING_FOR_REVIEW",
          },
        });
      }
      return buildResponse({
        externalState: "IN_BETA_TESTING",
        groupIds: ["external-1"],
        submission: { id: "submission-auto", state: "APPROVED" },
      });
    }
    if (
      method === "POST" &&
      path === "/betaGroups/external-1/relationships/builds"
    ) {
      return null;
    }
    if (method === "POST" && path === "/betaAppReviewSubmissions") {
      return {
        data: {
          type: "betaAppReviewSubmissions",
          id: "submission-auto",
          attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
        },
      };
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  const result = await ensureExternalTesting({
    request,
    appId: "app-1",
    marketingVersion: "2.2.10016",
    buildNumber: "37.1",
    group: {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    timeoutMs: 10_000,
    intervalMs: 1,
    sleep: async () => {},
    log: () => {},
  });

  assert.equal(result.status, "submitted_and_approved");
  assert.equal(result.reviewState, "APPROVED");
  assert.equal(result.externalState, "IN_BETA_TESTING");
  assert.equal(
    calls.filter(
      (call) =>
        call.method === "POST" && call.path === "/betaAppReviewSubmissions",
    ).length,
    1,
  );
});

test("ensureExternalTesting removes same-version builds that are still in review", async () => {
  const calls = [];
  let versionReads = 0;
  let buildReads = 0;
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, body: options.body });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) {
        versionReads += 1;
        if (versionReads === 1) return approvedVersionResponse();
        return {
          data: [
            {
              type: "builds",
              id: "stale-review",
              attributes: {
                version: "22.1",
                expired: false,
                processingState: "VALID",
              },
              relationships: {
                preReleaseVersion: {
                  data: { type: "preReleaseVersions", id: "pre-1" },
                },
                betaGroups: {
                  data: [{ type: "betaGroups", id: "external-1" }],
                },
                betaAppReviewSubmission: {
                  data: {
                    type: "betaAppReviewSubmissions",
                    id: "submission-stale",
                  },
                },
                buildBetaDetail: {
                  data: { type: "buildBetaDetails", id: "detail-stale" },
                },
              },
            },
          ],
          included: [
            {
              type: "preReleaseVersions",
              id: "pre-1",
              attributes: { version: "2.2.10016" },
            },
            {
              type: "betaAppReviewSubmissions",
              id: "submission-stale",
              attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
            },
            {
              type: "buildBetaDetails",
              id: "detail-stale",
              attributes: { externalBuildState: "WAITING_FOR_BETA_REVIEW" },
            },
          ],
        };
      }
      buildReads += 1;
      if (buildReads === 1) {
        return buildResponse({ groupIds: ["external-1"] });
      }
      if (buildReads === 2) {
        return buildResponse({ groupIds: ["external-1"] });
      }
      return buildResponse({
        externalState: "IN_BETA_TESTING",
        groupIds: ["external-1"],
        submission: { id: "submission-new", state: "APPROVED" },
      });
    }
    if (
      method === "DELETE" &&
      path === "/builds/stale-review/relationships/betaGroups"
    ) {
      return null;
    }
    if (method === "PATCH" && path === "/builds/stale-review") {
      return null;
    }
    if (method === "POST" && path === "/betaAppReviewSubmissions") {
      return {
        data: {
          type: "betaAppReviewSubmissions",
          id: "submission-new",
          attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
        },
      };
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  const result = await ensureExternalTesting({
    request,
    appId: "app-1",
    marketingVersion: "2.2.10016",
    buildNumber: "37.1",
    group: {
      id: "external-1",
      attributes: { name: "外部测试", isInternalGroup: false },
    },
    timeoutMs: 10_000,
    intervalMs: 1,
    sleep: async () => {},
    log: () => {},
  });

  assert.equal(result.reviewState, "APPROVED");
  assert.ok(
    calls.some(
      (call) =>
        call.method === "DELETE" &&
        call.path === "/builds/stale-review/relationships/betaGroups" &&
        call.body?.data?.[0]?.id === "external-1",
    ),
  );
  assert.ok(
    calls.some(
      (call) =>
        call.method === "PATCH" &&
        call.path === "/builds/stale-review" &&
        call.body?.data?.attributes?.expired === true,
    ),
  );
  assert.ok(
    calls.some(
      (call) =>
        call.method === "POST" &&
        call.path === "/betaAppReviewSubmissions" &&
        call.body?.data?.relationships?.build?.data?.id === "build-1",
    ),
  );
});

test("ensureExternalTesting waits after submitting on an approved release line", async () => {
  const calls = [];
  let buildReads = 0;
  let currentTime = 0;
  const request = async (method, path, options = {}) => {
    calls.push({ method, path, body: options.body });
    if (method === "GET" && path === "/builds") {
      if (!options.query?.["filter[version]"]) return approvedVersionResponse();
      buildReads += 1;
      if (buildReads === 1) return buildResponse({ groupIds: [] });
      if (buildReads === 2) {
        return buildResponse({ groupIds: ["external-1"] });
      }
      return buildResponse({
        externalState: "WAITING_FOR_BETA_REVIEW",
        groupIds: ["external-1"],
        submission: { id: "submission-wait", state: "WAITING_FOR_REVIEW" },
      });
    }
    if (
      method === "POST" &&
      path === "/betaGroups/external-1/relationships/builds"
    ) {
      return null;
    }
    if (method === "POST" && path === "/betaAppReviewSubmissions") {
      return {
        data: {
          type: "betaAppReviewSubmissions",
          id: "submission-wait",
          attributes: { betaReviewState: "WAITING_FOR_REVIEW" },
        },
      };
    }
    throw new Error(`unexpected ${method} ${path}`);
  };

  await assert.rejects(
    ensureExternalTesting({
      request,
      appId: "app-1",
      marketingVersion: "2.2.10016",
      buildNumber: "37.1",
      group: {
        id: "external-1",
        attributes: { name: "外部测试", isInternalGroup: false },
      },
      timeoutMs: 100,
      intervalMs: 1,
      now: () => currentTime,
      sleep: async () => {
        currentTime += 200;
      },
      log: () => {},
    }),
    /提交后未在限定时间内自动放行/,
  );
  assert.equal(
    calls.filter(
      (call) =>
        call.method === "POST" && call.path === "/betaAppReviewSubmissions",
    ).length,
    1,
  );
});
