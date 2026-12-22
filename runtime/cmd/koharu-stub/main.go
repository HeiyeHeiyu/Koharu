// Command koharu-stub 是脚本化的测试用运行时进程（不随 Release 分发）。
//
// 行为由环境变量控制：
//   - KOHARU_STUB_MODE：explain（缺省）/ steps / hint / error:<code> / hang
//   - KOHARU_STUB_DELAY_MS：回答前延迟毫秒数（配合 hang 或忽略取消可模拟延迟不回）
//   - KOHARU_STUB_IGNORE_CANCEL=1：延迟期间忽略取消 / 超时
package main

import (
	"os"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/app"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/stub"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/version"
)

func main() {
	os.Exit(app.Run(app.Options{
		Program: "koharu-stub",
		Version: version.Version,
		Adapter: stub.FromEnv(os.Getenv),
		Args:    os.Args[1:],
		Getenv:  os.Getenv,
		Stdin:   os.Stdin,
		Stdout:  os.Stdout,
		Stderr:  os.Stderr,
	}))
}
