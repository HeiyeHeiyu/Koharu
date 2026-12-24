import { describe, it } from "node:test";
import assert from "node:assert/strict";

import {
  discoveryDirForPlatform,
  matchDiscoveryFiles,
  normalizeProjectDir,
  parseDiscoveryFileName,
} from "../../addons/koharu/opencode-plugin/src/discovery.js";

describe("normalizeProjectDir", () => {
  it("normalizes separators, dot segments and trailing slashes like Godot/Go", () => {
    assert.equal(normalizeProjectDir("D:\\Godot\\My Proj\\"), "D:/Godot/My Proj");
    assert.equal(normalizeProjectDir("D:/Godot/./a/../My Proj/"), "D:/Godot/My Proj");
    assert.equal(normalizeProjectDir("C:\\"), "C:/");
    assert.equal(normalizeProjectDir("/"), "/");
    assert.equal(normalizeProjectDir("  /home/u/proj/  "), "/home/u/proj");
    assert.equal(normalizeProjectDir(""), "");
    assert.equal(normalizeProjectDir(undefined), "");
  });
});

describe("discoveryDirForPlatform", () => {
  it("resolves per-platform bridge directory from env without touching disk", () => {
    assert.equal(
      discoveryDirForPlatform("win32", { LOCALAPPDATA: "C:/Users/u/AppData/Local/" }),
      "C:/Users/u/AppData/Local/koharu/bridge",
    );
    assert.equal(
      discoveryDirForPlatform("darwin", { HOME: "/Users/u/" }),
      "/Users/u/Library/Application Support/koharu/bridge",
    );
    assert.equal(
      discoveryDirForPlatform("linux", { XDG_STATE_HOME: "/tmp/xdg", HOME: "/home/u" }),
      "/tmp/xdg/koharu/bridge",
    );
    assert.equal(
      discoveryDirForPlatform("linux", { HOME: "/home/u" }),
      "/home/u/.local/state/koharu/bridge",
    );
    assert.throws(() => discoveryDirForPlatform("win32", { HOME: "C:/Users/u" }), /LOCALAPPDATA/);
    assert.throws(() => discoveryDirForPlatform("linux", {}), /HOME/);
  });
});

describe("parseDiscoveryFileName and matchDiscoveryFiles", () => {
  it("accepts only runtime-<pid>.json names and ignores temp files", () => {
    assert.equal(parseDiscoveryFileName("runtime-1234.json"), 1234);
    assert.equal(parseDiscoveryFileName("runtime-abc.json"), null);
    assert.equal(parseDiscoveryFileName("runtime-1.txt"), null);
    assert.equal(parseDiscoveryFileName(".runtime-1234.json.tmp"), null);
    assert.equal(parseDiscoveryFileName("other.json"), null);
  });

  function entry(pid, overrides = {}, nameOverride) {
    const rec = {
      port: 20000 + pid,
      token: `tok-${pid}`,
      bridge: 1,
      runtime: "0.1.0",
      pid,
      project_dir: "/proj/a",
      ...overrides,
    };
    return { name: nameOverride ?? `runtime-${pid}.json`, content: JSON.stringify(rec) };
  }

  it("matches by normalized project_dir, tolerates JSON whitespace and sorts newest pid first", () => {
    const files = [
      entry(100, { project_dir: "D:\\Proj\\A\\" }),
      entry(105, { project_dir: "d:/proj/a/" }),
      entry(101, { project_dir: "/proj/b" }),
      { name: "runtime-102.json", content: "{not json" },
      { name: "runtime-103.json", content: "null" },
      { name: "runtime-104.json", content: JSON.stringify({ port: "x" }) },
      { name: "notes.json", content: "{}" },
      { name: ".runtime-108.json.tmp", content: "{}" },
    ];
    const matched = matchDiscoveryFiles(files, "d:\\proj\\a", "win32");
    assert.deepEqual(
      matched.map((m) => m.pid),
      [105, 100],
    );
    assert.equal(matched[0].token, "tok-105");
    assert.equal(matched[0].fileName, "runtime-105.json");
  });

  it("rejects wrong bridge version, invalid port/token/pid mismatch and non-matching project", () => {
    const files = [
      entry(1, { bridge: 2 }),
      entry(2, { port: 0 }),
      entry(3, { port: 70000 }),
      entry(4, { token: "" }),
      entry(5, { pid: 999 }),
      entry(6, { pid: -1 }),
      entry(7, { project_dir: "/proj/other" }),
    ];
    assert.deepEqual(matchDiscoveryFiles(files, "/proj/a", "linux"), []);
  });
});
