// Package version 提供运行时版本、协议版本号与 --version 自述格式。
package version

import (
	"fmt"
	"runtime"
	"runtime/debug"
)

// Protocol 是插件与运行时之间的协议版本号；破坏性变更才 +1，新增可选字段不升。
const Protocol = 1

// Version 是运行时语义化版本；发布构建用 -ldflags -X 注入。
var Version = "0.1.0"

// ShortRevision 返回构建的 VCS 短哈希（7 位）；取不到时为 "unknown"。
func ShortRevision() string {
	info, ok := debug.ReadBuildInfo()
	if ok {
		for _, setting := range info.Settings {
			if setting.Key == "vcs.revision" && len(setting.Value) >= 7 {
				return setting.Value[:7]
			}
		}
	}
	return "unknown"
}

// String 返回 --version 单行：<program> <semver> (<短 hash>, go<版本>)。
func String(program string) string {
	return Line(program, Version)
}

// Line 用给定语义化版本拼 --version 单行，供装配层注入版本时复用同一格式。
func Line(program, semver string) string {
	if program == "" {
		program = "koharu-runtime"
	}
	return fmt.Sprintf("%s %s (%s, %s)", program, semver, ShortRevision(), runtime.Version())
}
