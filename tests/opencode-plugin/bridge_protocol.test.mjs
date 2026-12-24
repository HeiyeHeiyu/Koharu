import { describe, it } from "node:test";
import assert from "node:assert/strict";

import {
  PLUGIN_VERSION,
  backoffMs,
  buildAnswer,
  buildBridgeError,
  buildHello,
  buildPong,
  buildSessionChanged,
  decodeBridgeMessage,
  isExpectedHelloOk,
  mapFinishReason,
  mapOpencodeError,
} from "../../addons/koharu/opencode-plugin/src/bridge_protocol.js";

describe("bridge message builders", () => {
  it("uses plugin version 0.1.0 and bridge: 1 in hello, omitting desktop_version unless present", () => {
    assert.equal(PLUGIN_VERSION, "0.1.0");
    assert.deepEqual(buildHello({ token: "t-1" }), {
      type: "hello",
      payload: { token: "t-1", bridge: 1, plugin_version: "0.1.0" },
    });
    assert.deepEqual(buildHello({ token: "t-1", desktopVersion: "2.6.7", id: "h1" }), {
      type: "hello",
      id: "h1",
      payload: { token: "t-1", bridge: 1, plugin_version: "0.1.0", desktop_version: "2.6.7" },
    });
  });

  it("builds answer with required fields and omits absent optional fields", () => {
    const full = buildAnswer({ requestId: "r1", text: "hi", finish: "stop", sessionId: "ses_1", messageId: "msg_1" });
    assert.deepEqual(full, {
      type: "answer",
      payload: { request_id: "r1", text: "hi", finish: "stop", session_id: "ses_1", message_id: "msg_1" },
    });
    const minimal = buildAnswer({ requestId: "r2", text: "hi", sessionId: "ses_1" });
    assert.deepEqual(minimal.payload, { request_id: "r2", text: "hi", session_id: "ses_1" });
    assert.equal("finish" in minimal.payload, false);
    assert.equal("message_id" in minimal.payload, false);
  });

  it("builds bridge error, pong and session_changed shapes", () => {
    assert.deepEqual(buildBridgeError({ code: "agent_failed" }), {
      type: "error",
      payload: { code: "agent_failed" },
    });
    assert.deepEqual(buildBridgeError({ requestId: "r1", code: "quota_exceeded", message: "quota" }), {
      type: "error",
      payload: { request_id: "r1", code: "quota_exceeded", message: "quota" },
    });
    assert.deepEqual(buildPong(), { type: "pong", payload: {} });
    assert.deepEqual(buildSessionChanged("D:/Proj/A", "ses_2"), {
      type: "session_changed",
      payload: { project_dir: "D:/Proj/A", session_id: "ses_2" },
    });
  });
});

describe("decodeBridgeMessage and hello_ok", () => {
  it("parses string envelopes, ignores unknown fields and tolerates missing payload", () => {
    const env = decodeBridgeMessage('{"type":"ping","payload":{},"future":1}');
    assert.equal(env.type, "ping");
    assert.deepEqual(env.payload, {});
    assert.equal(env.id, "");
    assert.deepEqual(decodeBridgeMessage('{"type":"cancel","payload":{"request_id":"r"}}').payload, { request_id: "r" });
    assert.deepEqual(decodeBridgeMessage('{"type":"pong"}').payload, {});
  });

  it("rejects malformed input without throwing", () => {
    assert.equal(decodeBridgeMessage("{bad"), null);
    assert.equal(decodeBridgeMessage("null"), null);
    assert.equal(decodeBridgeMessage("[]"), null);
    assert.equal(decodeBridgeMessage('{"payload":{}}'), null);
    assert.equal(decodeBridgeMessage('{"type":"ping","payload":5}'), null);
  });

  it("only accepts bridge: 1 hello_ok", () => {
    assert.equal(isExpectedHelloOk({ type: "hello_ok", payload: { bridge: 1 } }), true);
    assert.equal(isExpectedHelloOk({ type: "hello_ok", payload: { bridge: 2 } }), false);
    assert.equal(isExpectedHelloOk({ type: "error", payload: { code: "unauthorized" } }), false);
  });
});

describe("backoffMs and mapping helpers", () => {
  it("backs off exponentially with cap and deterministic jitter=0", () => {
    assert.deepEqual([0, 1, 2, 3, 4, 5, 20].map((i) => backoffMs(i)), [250, 500, 1000, 2000, 4000, 5000, 5000]);
    assert.equal(backoffMs(-3), 250);
  });

  it("maps finish reasons to bridge stop/length/other (or omitted)", () => {
    assert.equal(mapFinishReason("stop"), "stop");
    assert.equal(mapFinishReason("length"), "length");
    assert.equal(mapFinishReason("tool-calls"), "other");
    assert.equal(mapFinishReason("content-filter"), "other");
    assert.equal(mapFinishReason(undefined), undefined);
  });

  it("maps opencode errors to stable bridge codes without leaking raw text", () => {
    assert.equal(mapOpencodeError({ status: 401, message: "Invalid token xyz" }), "unauthorized");
    assert.equal(mapOpencodeError({ type: "unauthorized", message: "please log in" }), "unauthorized");
    assert.equal(mapOpencodeError({ status: 429, message: "rate limit" }), "quota_exceeded");
    assert.equal(mapOpencodeError({ type: "insufficient_quota", message: "billing" }), "quota_exceeded");
    assert.equal(mapOpencodeError({ code: "session_not_found" }), "session_not_found");
    assert.equal(mapOpencodeError({ status: 404, message: "Session ses_abc does not exist" }), "session_not_found");
    assert.equal(mapOpencodeError({ code: "ECONNREFUSED", message: "connect ECONNREFUSED 127.0.0.1" }), "agent_failed");
    assert.equal(mapOpencodeError(new Error("model exploded with secret prompt")), "agent_failed");
  });
});
