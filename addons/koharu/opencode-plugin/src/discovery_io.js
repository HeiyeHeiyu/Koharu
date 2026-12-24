// 隔离的只读文件 IO：读取发现目录里的 runtime-*.json 原文，返回给纯函数 matchDiscoveryFiles。
// 绝不写文件；文件并发删除或读取失败时跳过该文件。

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

export function readDiscoveryDirFiles(dir) {
  let names;
  try {
    names = readdirSync(dir);
  } catch {
    return [];
  }
  const out = [];
  for (const name of names) {
    if (typeof name !== "string" || !name.startsWith("runtime-") || !name.endsWith(".json")) continue;
    try {
      const content = readFileSync(join(dir, name), "utf8");
      out.push({ name, content });
    } catch {
      // 与 runtime 正常退出删文件竞争时忽略即可
    }
  }
  return out;
}
