import { describe, it } from "node:test";
import assert from "node:assert/strict";

import {
  chooseSessionCandidate,
  extractTurnResult,
  isTurnTerminalEvent,
  latestSessionItemFromList,
  sessionChangedFromEvent,
} from "../../addons/koharu/opencode-plugin/src/session.js";
import { isSessionNotFoundError } from "../../addons/koharu/opencode-plugin/src/bridge_protocol.js";

const proj = "/proj/a";

describe("session resolution priority", () => {
  const given = { id: "ses_given", location: { directory: "/proj/a" }, time: {} };
  const latest = { id: "ses_latest", location: { directory: "/proj/a" }, time: {} };

  it("uses given session_id when session exists and belongs to project", () => {
    assert.deepEqual(
      chooseSessionCandidate({ requestedSessionId: "ses_given", existingSession: given, latestSession: latest, projectDir: proj }),
      { mode: "given", sessionId: "ses_given" },
    );
  });

  it("falls back to latest when given missing, foreign project, archived or child session", () => {
    for (const existingSession of [
      null,
      { id: "ses_given", location: { directory: "/proj/other" }, time: {} },
      { id: "ses_given", location: { directory: "/proj/a" }, time: { archived: 12345 } },
      { id: "ses_given", parentID: "ses_root", location: { directory: "/proj/a" }, time: {} },
    ]) {
      assert.deepEqual(
        chooseSessionCandidate({ requestedSessionId: "ses_given", existingSession, latestSession: latest, projectDir: proj }),
        { mode: "latest", sessionId: "ses_latest" },
      );
    }
  });

  it("chooses latest when no given id, and create when nothing usable exists", () => {
    assert.deepEqual(
      chooseSessionCandidate({ requestedSessionId: "", existingSession: given, latestSession: latest, projectDir: proj }),
      { mode: "latest", sessionId: "ses_latest" },
    );
    assert.deepEqual(
      chooseSessionCandidate({ requestedSessionId: "ses_missing", existingSession: null, latestSession: null, projectDir: proj }),
      { mode: "create" },
    );
  });

  it("latestSessionItemFromList unwraps {data:[...]} or arrays and filters project/root/archived", () => {
    const list = {
      data: [
        { id: "child", parentID: "ses_latest", location: { directory: "/proj/a" }, time: {} },
        { id: "arch", location: { directory: "/proj/a" }, time: { archived: 99 } },
        { id: "other", location: { directory: "/proj/b" }, time: {} },
        latest,
      ],
      cursor: {},
    };
    assert.deepEqual(latestSessionItemFromList(list, proj), latest);
    assert.deepEqual(latestSessionItemFromList([latest], proj), latest);
    assert.equal(latestSessionItemFromList({ data: [] }, proj), null);
    assert.equal(latestSessionItemFromList(undefined, proj), null);
  });
});

describe("session not found detection and events", () => {
  it("detects session-not-found causes only", () => {
    assert.equal(isSessionNotFoundError({ code: "session_not_found" }), true);
    assert.equal(isSessionNotFoundError(new Error("Session ses_1 does not exist")), true);
    assert.equal(isSessionNotFoundError({ status: 404, message: "session not found" }), true);
    assert.equal(isSessionNotFoundError({ status: 429, message: "rate limit" }), false);
    assert.equal(isSessionNotFoundError(new Error("file not found on disk")), false);
  });

  it("maps session.created events of matching root sessions to session_changed", () => {
    const ev = {
      type: "session.created",
      data: { sessionID: "ses_new", location: { directory: "D:\\Proj\\A\\" } },
    };
    assert.deepEqual(sessionChangedFromEvent(ev, "d:/proj/a", "win32"), {
      project_dir: "d:/proj/a",
      session_id: "ses_new",
    });
    assert.equal(sessionChangedFromEvent({ type: "session.created", data: { sessionID: "s1", parentID: "s0", location: { directory: proj } } }, proj), null);
    assert.equal(sessionChangedFromEvent({ type: "session.created", data: { sessionID: "s1", location: { directory: "/other" } } }, proj), null);
    assert.equal(sessionChangedFromEvent({ type: "session.status", data: { sessionID: "s1", status: { type: "idle" } } }, proj), null);
    assert.equal(sessionChangedFromEvent(null, proj), null);
  });

  it("recognizes turn terminal events for the matching sessionID", () => {
    assert.deepEqual(
      isTurnTerminalEvent({ type: "session.execution.succeeded", data: { sessionID: "s1" } }, "s1"),
      { outcome: "succeeded" },
    );
    const failed = isTurnTerminalEvent(
      { type: "session.execution.failed", data: { sessionID: "s1", error: { type: "unauthorized", message: "no" } } },
      "s1",
    );
    assert.equal(failed.outcome, "failed");
    assert.equal(failed.error.type, "unauthorized");
    assert.deepEqual(
      isTurnTerminalEvent({ type: "session.status", data: { sessionID: "s1", status: { type: "idle" } } }, "s1"),
      { outcome: "idle" },
    );
    assert.deepEqual(
      isTurnTerminalEvent({ type: "session.execution.interrupted", data: { sessionID: "s1" } }, "s1"),
      { outcome: "interrupted" },
    );
    assert.equal(isTurnTerminalEvent({ type: "session.status", data: { sessionID: "s1", status: { type: "busy" } } }, "s1"), null);
    assert.equal(isTurnTerminalEvent({ type: "session.execution.succeeded", data: { sessionID: "other" } }, "s1"), null);
  });
});

describe("extractTurnResult", () => {
  it("only reads assistant messages after baseline and concatenates text parts only", () => {
    const messages = [
      { id: "m_old", type: "assistant", content: [{ type: "text", text: "旧回答不应混入" }] },
      { id: "u1", type: "user", text: "问题" },
      {
        id: "m1",
        type: "assistant",
        content: [
          { type: "reasoning", text: "思考过程不展示" },
          { type: "text", text: "第一段" },
          { type: "tool", name: "bash", state: { status: "completed" } },
        ],
        finish: "tool-calls",
      },
      { id: "m2", type: "assistant", content: [{ type: "text", text: "第二段" }], finish: "stop" },
    ];
    const res = extractTurnResult(messages, ["m_old"]);
    assert.deepEqual(res, { ok: true, text: "第一段\n第二段", finish: "stop", messageId: "m2" });
  });

  it("returns agent_failed on empty text and mapped code on assistant error without text", () => {
    assert.deepEqual(extractTurnResult([], []), { ok: false, code: "agent_failed" });
    assert.deepEqual(
      extractTurnResult([{ id: "a1", type: "assistant", content: [{ type: "reasoning", text: "只思考没正文" }], finish: "stop" }], []),
      { ok: false, code: "agent_failed" },
    );
    assert.deepEqual(
      extractTurnResult([{ id: "a1", type: "assistant", content: [], error: { status: 429, message: "quota" } }], []),
      { ok: false, code: "quota_exceeded" },
    );
  });
});
