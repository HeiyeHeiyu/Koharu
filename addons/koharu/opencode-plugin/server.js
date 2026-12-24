// Koharu opencode 专有插件入口（零构建 ESM；@opencode/plugin 由宿主虚拟模块注入，无 npm 依赖）。
// server 部件：读桥发现文件连 Go runtime /bridge，在只读 plan agent 会话里提问并回纯文本。
// 隔离原则：setup 任何异常都不外抛给宿主，不影响 opencode 正常会话；日志只记元数据。

import { Plugin } from "@opencode/plugin";

import { startKoharuService } from "./src/service.js";
import { discoveryDirForPlatform } from "./src/discovery.js";
import { readDiscoveryDirFiles } from "./src/discovery_io.js";

export default Plugin.define({
  id: "koharu",
  async setup(ctx) {
    try {
      const platform = process.platform;
      const env = process.env;
      const directory = ctx?.location?.directory || "";
      const projectDir = ctx?.location?.project?.canonical || directory;
      if (!projectDir || !globalThis.WebSocket) {
        // 缺项目目录或宿主无全局 WebSocket：不启动后台循环，正常返回空清理函数。
        return () => {};
      }
      const service = startKoharuService({
        projectDir,
        platform,
        session: ctx.session,
        eventSource: ctx.event,
        readCandidates: () => {
          const dir = discoveryDirForPlatform(platform, env);
          return readDiscoveryDirFiles(dir);
        },
        WebSocketCtor: globalThis.WebSocket,
        log: (event, fields = {}) => {
          try {
            // 只记元数据（事件名 / 状态 / 原因类别），绝不记 token、prompt、回答正文、project_dir。
            console.info(`[koharu] ${event} ${JSON.stringify(fields)}`);
          } catch {
            // ignore
          }
        },
      });
      service.start();
      // service.getStatus() / service.reconnect() 供后续 #57（Koharu 接入设置页）经 RPC / 状态绑定读取与手动重连。
      return async () => {
        try {
          await service.stop();
        } catch {
          // 清理异常也吞掉
        }
      };
    } catch {
      return () => {};
    }
  },
});
