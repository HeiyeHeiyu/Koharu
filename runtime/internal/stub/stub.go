// Package stub 提供测试用的脚本化 Adapter（koharu-stub 使用）：
// 按环境变量返回固定 result / hint / 错误 / 延迟 / 永不回应，供界面真机验证与 e2e 使用。
package stub

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/server"
)

// Adapter 是脚本化适配器。Mode 缺省为 explain；也可为 steps / hint / error:<code> / hang。
type Adapter struct {
	Mode         string
	Delay        time.Duration
	IgnoreCancel bool
}

// FromEnv 读取环境变量：KOHARU_STUB_MODE、KOHARU_STUB_DELAY_MS、KOHARU_STUB_IGNORE_CANCEL。
func FromEnv(getenv func(string) string) Adapter {
	if getenv == nil {
		getenv = func(string) string { return "" }
	}
	mode := getenv("KOHARU_STUB_MODE")
	if mode == "" {
		mode = "explain"
	}
	delayMS := 0
	if raw := getenv("KOHARU_STUB_DELAY_MS"); raw != "" {
		if parsed, err := strconv.Atoi(raw); err == nil && parsed > 0 {
			delayMS = parsed
		}
	}
	return Adapter{
		Mode:         mode,
		Delay:        time.Duration(delayMS) * time.Millisecond,
		IgnoreCancel: getenv("KOHARU_STUB_IGNORE_CANCEL") == "1",
	}
}

// Dispatch 按脚本回答一次请求。
func (a Adapter) Dispatch(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
	if a.Mode == "hang" {
		select {}
	}
	if a.Delay > 0 {
		if a.IgnoreCancel {
			time.Sleep(a.Delay)
		} else {
			timer := time.NewTimer(a.Delay)
			defer timer.Stop()
			select {
			case <-ctx.Done():
				return protocol.ResultPayload{}, ctx.Err()
			case <-timer.C:
			}
		}
	}
	switch {
	case a.Mode == "" || a.Mode == "explain":
		return explainResult(req.AnchorRef, "explain", 3), nil
	case a.Mode == "steps":
		return explainResult(req.AnchorRef, "steps", 4), nil
	case a.Mode == "hint":
		return protocol.ResultPayload{
			Output: protocol.Output{
				Kind:      "hint",
				AnchorRef: req.AnchorRef,
				Payload:   map[string]any{"text": "这段逻辑有点绕，先看它在哪里被调用，再回来读这一行。"},
			},
			Session: stubSession(),
		}, nil
	case strings.HasPrefix(a.Mode, "error:"):
		code := protocol.ErrorCode(strings.TrimPrefix(a.Mode, "error:"))
		if !code.Valid() {
			code = protocol.ErrInternal
		}
		return protocol.ResultPayload{}, &server.AdapterError{Code: code, Message: "stub error"}
	default:
		return protocol.ResultPayload{}, &server.AdapterError{Code: protocol.ErrInternal, Message: "unknown stub mode"}
	}
}

var stubBeatTexts = []string{
	"先看这里。这一行在改玩家的速度。",
	"这个数值只在启动时读一次。",
	"之后每帧都重新赋值，所以它看着像没变。",
	"先把赋值挪进 _physics_process。",
}

func explainResult(anchorRef, kind string, beatCount int) protocol.ResultPayload {
	beats := make([]map[string]any, 0, beatCount)
	for i := 0; i < beatCount; i++ {
		beat := map[string]any{
			"id":   fmt.Sprintf("b%d", i+1),
			"text": stubBeatTexts[i],
		}
		if i == 0 {
			beat["code_ref"] = "res://player.gd:12"
		}
		beats = append(beats, beat)
	}
	return protocol.ResultPayload{
		Output: protocol.Output{
			Kind:      kind,
			AnchorRef: anchorRef,
			Payload: map[string]any{
				"concept": "这一行把速度写成固定值，覆盖了别处的改动。",
				"where":   "res://player.gd 第 12 行的 `speed = 0.0`。",
				"how":     "脚本启动时读一次 0.0，之后每帧再写一遍。",
				"verify":  "在检查器里改速度后跑起来，看它是否立刻回到 0。",
				"next":    "把赋值挪进 `_physics_process`，需要时再改。",
				"beats":   beats,
			},
		},
		Session: stubSession(),
	}
}

func stubSession() *protocol.SessionRef {
	return &protocol.SessionRef{ID: "stub-session-1", MessageID: "stub-message-1"}
}
