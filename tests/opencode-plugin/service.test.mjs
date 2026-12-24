import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { createTurnRouter } from "../../addons/koharu/opencode-plugin/src/turn_router.js";
import { startKoharuService } from "../../addons/koharu/opencode-plugin/src/service.js";

function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

function until(cond) {
  if (cond()) return Promise.resolve();
  const gate = deferred();
  const timer = setTimeout(() => {
    activeWatchers.delete(check);
    gate.reject(new Error("until condition timed out"));
  }, 3000);
  const check = () => {
    if (cond()) {
      clearTimeout(timer);
      gate.resolve();
    }
  };
  activeWatchers.add(check);
  return gate.promise.finally(() => activeWatchers.delete(check));
}

const activeWatchers = new Set();
function notify() {
  for (const w of [...activeWatchers]) w();
}

describe("createTurnRouter", () => {
  it("resolves matching waitTurn once, cleans up listener, and handles signal abort", async () => {
    const router = createTurnRouter();
    const p1 = router.waitTurn("ses_a", {});
    assert.equal(router.pendingCount(), 1);
    router.handleEvent({ type: "session.text.delta", data: { sessionID: "ses_a" } });
    assert.equal(router.pendingCount(), 1, "delta is not terminal");
    router.handleEvent({ type: "session.execution.succeeded", data: { sessionID: "other" } });
    router.handleEvent({ type: "session.execution.succeeded", data: { sessionID: "ses_a" } });
    assert.deepEqual(await p1, { outcome: "succeeded" });
    assert.equal(router.pendingCount(), 0, "resolved waiter removed");

    const ac = new AbortController();
    const p2 = router.waitTurn("ses_b", { signal: ac.signal });
    ac.abort();
    assert.deepEqual(await p2, { outcome: "cancelled" });
    assert.equal(router.pendingCount(), 0);
  });
});

class FakeWebSocket {
  static instances = [];
  static CONNECTING = 0;
  static OPEN = 1;
  static CLOSED = 3;

  constructor(url) {
    this.url = url;
    this.readyState = FakeWebSocket.CONNECTING;
    this.sent = [];
    FakeWebSocket.instances.push(this);
    queueMicrotask(notify);
  }
  send(text) {
    this.sent.push(JSON.parse(text));
    queueMicrotask(notify);
  }
  close() {
    if (this.readyState === FakeWebSocket.CLOSED) return;
    this.readyState = FakeWebSocket.CLOSED;
    queueMicrotask(() => {
      this.onclose?.({ code: 1000 });
      notify();
    });
  }
  emitOpen() {
    this.readyState = FakeWebSocket.OPEN;
    this.onopen?.();
    notify();
  }
  emitMessage(obj) {
    this.onmessage?.({ data: JSON.stringify(obj) });
    queueMicrotask(notify);
  }
}

function makeFakeEventStream() {
  const queue = [];
  let wake = null;
  const ac = new AbortController();
  const iterable = {
    async *[Symbol.asyncIterator]() {
      while (!ac.signal.aborted) {
        if (queue.length === 0) {
          await new Promise((resolve) => {
            wake = resolve;
            ac.signal.addEventListener("abort", resolve, { once: true });
          });
          wake = null;
          continue;
        }
        yield queue.shift();
      }
    },
  };
  return {
    push(ev) {
      queue.push(ev);
      wake?.();
      notify();
    },
    subscribe(opts) {
      opts?.signal?.addEventListener("abort", () => {
        ac.abort();
        wake?.();
      }, { once: true });
      return iterable;
    },
  };
}

function discFile(port, token, pid, projectDir = "/proj/a") {
  return {
    name: `runtime-${pid}.json`,
    content: JSON.stringify({ port, token, bridge: 1, runtime: "0.1.0", pid, project_dir: projectDir }),
  };
}

function makeMinimalSession() {
  return {
    get: async () => null,
    list: async () => ({ data: [] }),
    create: async () => ({ id: "s" }),
    switchAgent: async () => {},
    prompt: async () => ({}),
    context: async () => [],
    interrupt: async () => ({ interrupted: true }),
  };
}

describe("startKoharuService (in-memory fake sockets, zero real network/sleep)", () => {
  it("skips dead stale discovery candidates, connects to valid one, forwards session_changed, and stops cleanly", async () => {
    FakeWebSocket.instances = [];
    const stream = makeFakeEventStream();
    const logEvents = [];
    const files = [discFile(2002, "newer-stale-token", 22), discFile(1001, "valid-token", 11)];
    const service = startKoharuService({
      projectDir: "/proj/a",
      platform: "linux",
      session: makeMinimalSession(),
      eventSource: stream,
      readCandidates: () => files,
      WebSocketCtor: FakeWebSocket,
      handshakeTimeoutMs: 1000,
      reconnectBaseMs: 5,
      reconnectMaxMs: 20,
      log: (event, fields) => {
        logEvents.push({ event, ...fields });
        queueMicrotask(notify);
      },
    });
    service.start();

    await until(() => FakeWebSocket.instances.length >= 1);
    const ws1 = FakeWebSocket.instances[0];
    assert.equal(ws1.url, "ws://127.0.0.1:2002/bridge", "newest pid tried first");
    ws1.emitOpen();
    ws1.emitMessage({ type: "error", payload: { code: "unauthorized" } });

    await until(() => FakeWebSocket.instances.some((s) => s.url.endsWith(":1001/bridge")));
    const good = FakeWebSocket.instances.find((s) => s.url.endsWith(":1001/bridge"));
    good.emitOpen();
    good.emitMessage({ type: "hello_ok", payload: { runtime: "0.1.0", bridge: 1 } });

    await until(() => logEvents.some((l) => l.event === "bridge_ready"));
    stream.push({ type: "session.created", data: { sessionID: "ses_manual", location: { directory: "/proj/a" } } });
    await until(() => good.sent.some((m) => m.type === "session_changed"));
    assert.deepEqual(good.sent.find((m) => m.type === "session_changed").payload, {
      project_dir: "/proj/a",
      session_id: "ses_manual",
    });
    assert.ok(!JSON.stringify(logEvents).includes("stale-token"));
    assert.ok(!JSON.stringify(logEvents).includes("valid-token"));

    await service.stop();
    assert.equal(good.readyState, FakeWebSocket.CLOSED);
  });

  it("update_required handshake failure is logged with status and stays isolated", async () => {
    FakeWebSocket.instances = [];
    const stream = makeFakeEventStream();
    const logs = [];
    const service = startKoharuService({
      projectDir: "/proj/a",
      platform: "linux",
      session: makeMinimalSession(),
      eventSource: stream,
      readCandidates: () => [discFile(3001, "t", 31)],
      WebSocketCtor: FakeWebSocket,
      handshakeTimeoutMs: 1000,
      reconnectBaseMs: 50,
      reconnectMaxMs: 50,
      log: (event, fields) => {
        logs.push({ event, ...fields });
        queueMicrotask(notify);
      },
    });
    service.start();
    await until(() => FakeWebSocket.instances.length >= 1);
    FakeWebSocket.instances[0].emitOpen();
    FakeWebSocket.instances[0].emitMessage({ type: "error", payload: { code: "protocol_incompatible" } });
    await until(() => logs.some((l) => l.status === "update_required"));
    await service.stop();
  });
});
