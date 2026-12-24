import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { createRequestTracker } from "../../addons/koharu/opencode-plugin/src/tracker.js";
import { runAsk } from "../../addons/koharu/opencode-plugin/src/ask_runner.js";
import { createBridgeConnection } from "../../addons/koharu/opencode-plugin/src/connection.js";
import { createTurnRouter } from "../../addons/koharu/opencode-plugin/src/turn_router.js";

function withTimeout(promise, ms = 500) {
  let timer;
  return Promise.race([
    promise.finally(() => clearTimeout(timer)),
    new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error(`test timeout after ${ms}ms`)), ms);
    }),
  ]);
}

function flushMicrotasks() {
  return Promise.resolve().then(() => Promise.resolve()).then(() => Promise.resolve());
}

function makeFakeSession(overrides = {}) {
  const calls = { get: [], list: [], create: [], switchAgent: [], prompt: [], interrupt: [], context: [] };
  let contextQueue = [
    [{ id: "m_old", type: "assistant", content: [{ type: "text", text: "历史旧答" }] }],
    [
      { id: "m_old", type: "assistant", content: [{ type: "text", text: "历史旧答" }] },
      { id: "a_default", type: "assistant", content: [{ type: "text", text: "默认新回答" }], finish: "stop" },
    ],
  ];
  const s = {
    calls,
    get: async (input) => {
      calls.get.push(input);
      return { id: input.sessionID, location: { directory: "/proj/a" }, time: {} };
    },
    list: async (input) => {
      calls.list.push(input);
      return { data: [{ id: "ses_latest", location: { directory: "/proj/a" }, time: {} }], cursor: {} };
    },
    create: async (input) => {
      calls.create.push(input);
      return { id: "ses_created", location: { directory: input.location?.directory || "/proj/a" }, time: {} };
    },
    switchAgent: async (input) => {
      calls.switchAgent.push(input);
    },
    prompt: async (input) => {
      calls.prompt.push(input);
      return { id: "inbox_1", sessionID: input.sessionID };
    },
    interrupt: async (input) => {
      calls.interrupt.push(input);
      return { interrupted: true };
    },
    context: async (input) => {
      calls.context.push(input);
      return contextQueue.shift() ?? [];
    },
  };
  const defaults = {
    get: async (input) => {
      calls.get.push(input);
      if (input.sessionID !== "ses_given") {
        const e = new Error("Session not found");
        e.code = "session_not_found";
        throw e;
      }
      return { id: "ses_given", location: { directory: "/proj/a" }, time: {} };
    },
    list: s.list,
    create: s.create,
    switchAgent: s.switchAgent,
    prompt: s.prompt,
    interrupt: s.interrupt,
    context: s.context,
    ...overrides,
  };
  return { session: defaults, calls, setContextQueue: (q) => (contextQueue = q) };
}

describe("createRequestTracker pairing and late ignore", () => {
  it("allows only one begin, one finish, and ignores late/duplicate completion or cancel", () => {
    const t = createRequestTracker({ maxSettled: 4 });
    const tok = t.begin("r1");
    assert.ok(tok);
    assert.equal(t.begin("r1"), null, "duplicate begin must be ignored");
    t.attachSession("r1", tok, "ses_1");
    assert.equal(t.finish("r1", tok + 1), false, "wrong token finish ignored");
    assert.equal(t.finish("r1", tok), true);
    assert.equal(t.finish("r1", tok), false, "late duplicate finish ignored");
    assert.equal(t.cancel("r1"), null, "cancel after finish ignored");

    const tok2 = t.begin("r2");
    t.attachSession("r2", tok2, "ses_2");
    assert.deepEqual(t.cancel("r2"), { sessionId: "ses_2" });
    assert.equal(t.finish("r2", tok2), false, "late finish after cancel ignored");
    assert.equal(t.cancel("r2"), null, "duplicate cancel ignored");

    // Bounded settled cache: old tombstones can expire without affecting new work.
    for (let i = 0; i < 20; i++) {
      const tk = t.begin(`bulk-${i}`);
      t.finish(`bulk-${i}`, tk);
    }
    assert.equal(t.activeCount(), 0);
  });
});

describe("runAsk session priority, rebuild retry and plan read-only posture", () => {
  const baseDeps = {
    projectDir: "/proj/a",
    platform: "linux",
    waitTurn: async () => ({ outcome: "succeeded" }),
  };

  it("uses given session, switches to plan agent and never passes permission/allow fields", async () => {
    const { session, calls, setContextQueue } = makeFakeSession();
    setContextQueue([
      [{ id: "u_old", type: "user", text: "old" }],
      [
        { id: "u_old", type: "user", text: "old" },
        { id: "a_new", type: "assistant", content: [{ type: "text", text: "新回答" }], finish: "stop" },
      ],
    ]);
    const res = await runAsk(
      { request_id: "r1", prompt: "问句", session_id: "ses_given", agent: "plan" },
      { ...baseDeps, session },
    );
    assert.equal(res.ok, true);
    assert.equal(res.text, "新回答");
    assert.equal(res.sessionId, "ses_given");
    assert.equal(res.messageId, "a_new");
    assert.deepEqual(res.finish, "stop");
    assert.equal(calls.list.length, 0, "list not called when given session valid");
    assert.deepEqual(calls.switchAgent, [{ sessionID: "ses_given", agent: "plan" }]);
    assert.deepEqual(calls.prompt, [{ sessionID: "ses_given", text: "问句" }]);
  });

  it("falls back to project latest then create, creating with agent plan and no permissions", async () => {
    const { session, calls } = makeFakeSession();
    const res = await runAsk({ request_id: "r", prompt: "问" }, { ...baseDeps, session });
    assert.equal(res.ok, true);
    assert.equal(res.sessionId, "ses_latest");
    assert.equal(calls.get.length, 0);

    const second = makeFakeSession();
    second.session.list = async (input) => {
      second.calls.list.push(input);
      return { data: [] };
    };
    const res2 = await runAsk({ request_id: "r2", prompt: "问2" }, { ...baseDeps, session: second.session });
    assert.equal(res2.ok, true);
    assert.equal(res2.sessionId, "ses_created");
    assert.equal(second.calls.create.length, 1);
    assert.equal(second.calls.create[0].agent, "plan");
    assert.equal("permissions" in second.calls.create[0], false);
  });

  it("rebuilds session once inside the same ask on session-not-found, and stops after second failure", async () => {
    let promptCalls = 0;
    let createdCount = 0;
    const { session } = makeFakeSession();
    session.prompt = async () => {
      promptCalls++;
      throw Object.assign(new Error("session not found"), { code: "session_not_found" });
    };
    session.create = async (input) => {
      createdCount++;
      return { id: `ses_new_${createdCount}`, location: { directory: input.location.directory } };
    };
    const res = await runAsk({ request_id: "r", prompt: "问" }, { ...baseDeps, session });
    assert.deepEqual(res, { ok: false, code: "agent_failed" });
    assert.equal(promptCalls, 2);
    assert.equal(createdCount, 1, "exactly one rebuild attempt");
  });

  it("does not rebuild session on quota errors and maps error code", async () => {
    let promptCalls = 0;
    const { session } = makeFakeSession();
    session.prompt = async () => {
      promptCalls++;
      throw Object.assign(new Error("quota"), { status: 429 });
    };
    const res = await runAsk({ request_id: "r", prompt: "问" }, { ...baseDeps, session });
    assert.deepEqual(res, { ok: false, code: "quota_exceeded" });
    assert.equal(promptCalls, 1);
  });

  it("never misses a terminal event emitted synchronously inside session.prompt", async () => {
    const router = createTurnRouter();
    const { session } = makeFakeSession();
    session.prompt = async (input) => {
      // 模拟极快回合：prompt RPC 还没返回就发出了终态事件
      router.handleEvent({ type: "session.execution.succeeded", data: { sessionID: input.sessionID } });
      return { id: "inbox" };
    };
    const res = await withTimeout(
      runAsk(
        { request_id: "r", prompt: "快问" },
        { ...baseDeps, session, waitTurn: (sid, opts) => router.waitTurn(sid, opts) },
      ),
    );
    assert.equal(res.ok, true);
    assert.equal(res.text, "默认新回答");
  });

  it("ignores stale terminal idle before our user message / answer exists and waits for real turn", async () => {
    let waitCalls = 0;
    const { session, setContextQueue } = makeFakeSession();
    // 第一次终态后还没有新 user / assistant 消息（上一轮残留 idle），第二次才有本轮新回答
    setContextQueue([
      [{ id: "old_u", type: "user", text: "上一轮" }],
      [{ id: "old_u", type: "user", text: "上一轮" }],
      [
        { id: "old_u", type: "user", text: "上一轮" },
        { id: "new_a", type: "assistant", content: [{ type: "text", text: "本轮答案" }], finish: "stop" },
      ],
    ]);
    const fakeWait = async () => {
      waitCalls++;
      return waitCalls === 1 ? { outcome: "idle" } : { outcome: "succeeded" };
    };
    const res = await withTimeout(
      runAsk({ request_id: "r", prompt: "本轮" }, { ...baseDeps, session, waitTurn: fakeWait }),
    );
    assert.equal(res.ok, true);
    assert.equal(res.text, "本轮答案");
    assert.equal(waitCalls, 2, "stale idle must trigger a re-armed waitTurn");
  });

  it("races a hanging session.prompt against cancellation and returns promptly", async () => {
    const { session } = makeFakeSession();
    session.prompt = () => new Promise(() => {}); // 永远挂起
    const ac = new AbortController();
    const p = runAsk(
      { request_id: "r", prompt: "挂起测试" },
      { ...baseDeps, session, signal: ac.signal },
    );
    setTimeout(() => ac.abort(), 20);
    const res = await withTimeout(p, 500);
    assert.deepEqual(res, { cancelled: true });
  });

  it("budget timeout actually aborts real turnRouter waiters and cleans listener", async () => {
    const router = createTurnRouter();
    const { session, setContextQueue } = makeFakeSession();
    setContextQueue([[], []]); // 没有任何回答
    const p = runAsk(
      { request_id: "r-budget", prompt: "不回" },
      {
        ...baseDeps,
        session,
        turnBudgetMs: 40,
        waitTurn: (sid, opts) => router.waitTurn(sid, opts),
      },
    );
    const res = await withTimeout(p, 800);
    assert.equal(res.ok, false);
    assert.equal(router.pendingCount(), 0, "turnRouter listener must be removed after budget timeout");
  });

  it("maps Desktop-side interrupted (not our cancel) to a terminal error so Godot is not left waiting", async () => {
    const { session, setContextQueue } = makeFakeSession();
    setContextQueue([[], []]);
    const res = await runAsk(
      { request_id: "r", prompt: "问" },
      { ...baseDeps, session, waitTurn: async () => ({ outcome: "interrupted" }) },
    );
    assert.equal(res.cancelled, undefined);
    assert.equal(res.ok, false);
    assert.equal(res.code, "agent_failed");
  });
});

function makeFakeSocketHarness() {
  const sent = [];
  let closed = 0;
  return {
    sent,
    sendRaw: (obj) => sent.push(obj),
    close: () => {
      closed++;
    },
    closeCount: () => closed,
  };
}

describe("createBridgeConnection", () => {
  it("sends hello on open, answers ping after hello_ok, ignores ask before ready", async () => {
    const h = makeFakeSocketHarness();
    const { session } = makeFakeSession();
    const conn = createBridgeConnection({
      token: "bridge-tok",
      session,
      projectDir: "/proj/a",
      platform: "linux",
      waitTurn: async () => ({ outcome: "succeeded" }),
      sendRaw: h.sendRaw,
      close: h.close,
    });
    conn.open();
    assert.equal(h.sent.length, 1);
    assert.equal(h.sent[0].type, "hello");
    assert.equal(h.sent[0].payload.token, "bridge-tok");
    assert.equal(h.sent[0].payload.bridge, 1);

    conn.handleRaw({ type: "ping", payload: {} });
    assert.equal(h.sent.length, 1, "no pong before hello_ok");
    conn.handleRaw({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 1 } });
    assert.equal(conn.isReady(), true);
    conn.handleRaw({ type: "ping", payload: {} });
    assert.equal(h.sent.at(-1).type, "pong");
    conn.handleRaw({ type: "future_type", payload: {} });
    await conn.idle();
    assert.equal(h.sent.at(-1).type, "pong");
  });

  it("handshake error closes socket and reports update_required vs retryable token mismatch", () => {
    for (const [code, expected] of [
      ["protocol_incompatible", "update_required"],
      ["unauthorized", "retry"],
    ]) {
      const h = makeFakeSocketHarness();
      const failures = [];
      const conn = createBridgeConnection({
        token: "bridge-tok",
        session: makeFakeSession().session,
        projectDir: "/proj/a",
        platform: "linux",
        waitTurn: async () => ({ outcome: "succeeded" }),
        sendRaw: h.sendRaw,
        close: h.close,
        onHandshakeFailure: (reason) => failures.push(reason),
      });
      conn.open();
      conn.handleRaw({ type: "error", payload: { code } });
      assert.deepEqual(failures, [expected]);
      assert.equal(h.closeCount(), 1);
      assert.equal(conn.isReady(), false);
    }
  });

  it("treats hello_ok with wrong bridge version as update_required and closes", () => {
    const h = makeFakeSocketHarness();
    const failures = [];
    const conn = createBridgeConnection({
      token: "t",
      session: makeFakeSession().session,
      projectDir: "/proj/a",
      platform: "linux",
      waitTurn: async () => ({ outcome: "succeeded" }),
      sendRaw: h.sendRaw,
      close: h.close,
      onHandshakeFailure: (reason) => failures.push(reason),
    });
    conn.open();
    conn.handleRaw({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 2 } });
    assert.deepEqual(failures, ["update_required"]);
    assert.equal(h.closeCount(), 1);
    assert.equal(conn.isReady(), false);
  });

  it("logs ask_end metadata without prompt or answer text", async () => {
    const h = makeFakeSocketHarness();
    const { session } = makeFakeSession();
    const meta = [];
    const conn = createBridgeConnection({
      token: "t",
      session,
      projectDir: "/proj/a",
      platform: "linux",
      waitTurn: async () => ({ outcome: "succeeded" }),
      sendRaw: h.sendRaw,
      close: h.close,
      log: (event, fields) => meta.push({ event, ...fields }),
    });
    conn.open();
    conn.handleRaw({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 1 } });
    conn.handleRaw({ type: "ask", payload: { request_id: "req-meta", prompt: "秘密提示词绝不能进日志", agent: "plan" } });
    await conn.idle();
    const endLog = meta.find((m) => m.event === "ask_end");
    assert.ok(endLog, "expected ask_end metadata log");
    assert.equal(endLog.request_id, "req-meta");
    assert.equal(typeof endLog.duration_ms, "number");
    assert.ok(endLog.text_length > 0);
    const serialized = JSON.stringify(meta);
    assert.equal(serialized.includes("秘密提示词"), false);
    assert.equal(serialized.includes("默认新回答"), false);
    assert.equal(serialized.includes("bridge-only-token"), false);
  });

  it("answers ask once, forwards session_changed only when ready, and ignores late answer after cancel", async () => {
    const h = makeFakeSocketHarness();
    let releaseTurn;
    const turnGate = new Promise((resolve) => {
      releaseTurn = resolve;
    });
    const { session, calls } = makeFakeSession();
    const conn = createBridgeConnection({
      token: "t",
      session,
      projectDir: "/proj/a",
      platform: "linux",
      waitTurn: async () => {
        await turnGate;
        return { outcome: "succeeded" };
      },
      sendRaw: h.sendRaw,
      close: h.close,
    });

    // session_changed before ready -> not sent
    conn.emitSessionCreated({ type: "session.created", data: { sessionID: "ses_u1", location: { directory: "/proj/a" } } });
    assert.equal(h.sent.filter((m) => m.type === "session_changed").length, 0);

    conn.open();
    conn.handleRaw({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 1 } });
    conn.emitSessionCreated({ type: "session.created", data: { sessionID: "ses_u1", location: { directory: "/proj/a" } } });
    assert.equal(h.sent.filter((m) => m.type === "session_changed").length, 1);

    // Normal ask round trip on its own connection below; here first test cancel path:
    conn.handleRaw({ type: "ask", id: "a1", payload: { request_id: "req-1", prompt: "秘密问句", agent: "plan" } });
    await flushMicrotasks();
    conn.handleRaw({ type: "cancel", payload: { request_id: "req-1" } });
    releaseTurn();
    await conn.idle();
    // cancel 后不发 answer / error；只 interrupt 一次对应会话
    assert.equal(h.sent.some((m) => m.type === "answer" || m.type === "error"), false);
    assert.equal(calls.interrupt.length, 1);
    assert.equal(calls.interrupt[0].sessionID, "ses_latest");
    assert.equal(calls.interrupt[0].resume, false);

    // 重复 cancel 不再 interrupt；迟到未知 id cancel 忽略
    conn.handleRaw({ type: "cancel", payload: { request_id: "req-1" } });
    conn.handleRaw({ type: "cancel", payload: { request_id: "never-seen" } });
    assert.equal(calls.interrupt.length, 1);
  });

  it("completes a normal ask with answer payload containing session and message_id", async () => {
    const h = makeFakeSocketHarness();
    const { session, setContextQueue } = makeFakeSession();
    setContextQueue([
      [],
      [{ id: "a_1", type: "assistant", content: [{ type: "text", text: "回答正文" }], finish: "length" }],
    ]);
    const conn = createBridgeConnection({
      token: "t",
      session,
      projectDir: "/proj/a",
      platform: "linux",
      waitTurn: async () => ({ outcome: "succeeded" }),
      sendRaw: h.sendRaw,
      close: h.close,
    });
    conn.open();
    conn.handleRaw({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 1 } });
    conn.handleRaw({ type: "ask", payload: { request_id: "req-ok", prompt: "问", agent: "plan" } });
    await conn.idle();
    const answers = h.sent.filter((m) => m.type === "answer");
    assert.equal(answers.length, 1);
    assert.equal(answers[0].payload.request_id, "req-ok");
    assert.equal(answers[0].payload.text, "回答正文");
    assert.equal(answers[0].payload.finish, "length");
    assert.equal(answers[0].payload.session_id, "ses_latest");
    assert.equal(answers[0].payload.message_id, "a_1");
  });
});
