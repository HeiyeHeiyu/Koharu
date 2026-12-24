package main

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	goruntime "runtime"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/app"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/server"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/version"
)

const helperEnv = "KOHARU_TEST_HELPER_PROCESS"

// TestHelperProcess 不是真正的测试：父测试用环境变量标记重新执行本测试二进制来跑真实 main。
func TestHelperProcess(t *testing.T) {
	if os.Getenv(helperEnv) != "runtime" {
		return
	}
	args := []string{}
	for i, arg := range os.Args {
		if arg == "--" {
			args = os.Args[i+1:]
			break
		}
	}
	os.Exit(app.Run(app.Options{
		Program: "koharu-runtime",
		Version: version.Version,
		Args:    args,
		Getenv:  os.Getenv,
		Stdin:   os.Stdin,
		Stdout:  os.Stdout,
		Stderr:  os.Stderr,
	}))
}

func isolatedEnv(extra map[string]string) []string {
	env := make([]string, 0, len(os.Environ())+len(extra)+1)
	for _, kv := range os.Environ() {
		name, _, _ := strings.Cut(kv, "=")
		if strings.HasPrefix(name, "KOHARU_") {
			continue
		}
		env = append(env, kv)
	}
	env = append(env, helperEnv+"=runtime")
	for key, value := range extra {
		env = append(env, key+"="+value)
	}
	return env
}

// helperCommand 为每个子进程隔离平台状态目录（LOCALAPPDATA / HOME / XDG_STATE_HOME），
// 保证发现文件测试绝不写真实用户目录。
func helperCommand(t *testing.T, extraEnv map[string]string, args ...string) (*exec.Cmd, map[string]string) {
	t.Helper()
	base := t.TempDir()
	merged := map[string]string{
		"LOCALAPPDATA":   filepath.Join(base, "localappdata"),
		"HOME":           filepath.Join(base, "home"),
		"XDG_STATE_HOME": filepath.Join(base, "xdg-state"),
	}
	for k, v := range extraEnv {
		merged[k] = v
	}
	cmdArgs := append([]string{"-test.run=^TestHelperProcess$", "--"}, args...)
	cmd := exec.Command(os.Args[0], cmdArgs...)
	cmd.Env = isolatedEnv(merged)
	return cmd, merged
}

func testGetenvFrom(env map[string]string) func(string) string {
	return func(key string) string { return env[key] }
}

func TestMissingTokenRefusesToStart(t *testing.T) {
	cmd, _ := helperCommand(t, nil)
	var stdout, stderr strings.Builder
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	if err == nil {
		t.Fatal("process without KOHARU_RUNTIME_TOKEN must exit non-zero")
	}
	var exitErr *exec.ExitError
	if !asExitError(err, &exitErr) || exitErr.ExitCode() == 0 {
		t.Fatalf("err = %v, want non-zero exit", err)
	}
	if stdout.Len() != 0 {
		t.Fatalf("stdout must stay empty when refusing to start, got %q", stdout.String())
	}
	if !strings.Contains(stderr.String(), "KOHARU_RUNTIME_TOKEN") {
		t.Fatalf("stderr should explain missing token, got %q", stderr.String())
	}
}

func asExitError(err error, target **exec.ExitError) bool {
	exitErr, ok := err.(*exec.ExitError)
	if ok {
		*target = exitErr
	}
	return ok
}

func TestVersionFlagNeedsNoToken(t *testing.T) {
	cmd, _ := helperCommand(t, nil, "--version")
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("--version failed: %v", err)
	}
	line := strings.TrimSpace(string(out))
	re := regexp.MustCompile(`^koharu-runtime [0-9]+\.[0-9]+\.[0-9]+ \(([0-9a-f]{7}|unknown), go[0-9]+\.[0-9]+(\.[0-9]+)?\)$`)
	if !re.MatchString(line) {
		t.Fatalf("--version output %q does not match contract", line)
	}
}

type readyInfo struct {
	Port     int    `json:"port"`
	Runtime  string `json:"runtime"`
	Protocol int    `json:"protocol"`
}

func readReadyLine(t *testing.T, reader *bufio.Reader) (readyInfo, string) {
	t.Helper()
	type result struct {
		line string
		err  error
	}
	ch := make(chan result, 1)
	go func() {
		line, err := reader.ReadString('\n')
		ch <- result{line, err}
	}()
	select {
	case r := <-ch:
		if r.err != nil {
			t.Fatalf("read ready line: %v", r.err)
		}
		if !strings.HasPrefix(r.line, "KOHARU_READY ") {
			t.Fatalf("first stdout line = %q, want KOHARU_READY prefix", r.line)
		}
		var info readyInfo
		if err := json.Unmarshal([]byte(strings.TrimPrefix(strings.TrimSpace(r.line), "KOHARU_READY ")), &info); err != nil {
			t.Fatalf("ready line JSON: %v (%q)", err, r.line)
		}
		return info, r.line
	case <-time.After(5 * time.Second):
		t.Fatal("timed out waiting for ready line")
		return readyInfo{}, ""
	}
}

func waitExit(t *testing.T, cmd *exec.Cmd, timeout time.Duration) time.Duration {
	t.Helper()
	start := time.Now()
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case err := <-done:
		if err != nil {
			t.Fatalf("process exited with error: %v", err)
		}
		return time.Since(start)
	case <-time.After(timeout):
		_ = cmd.Process.Kill()
		t.Fatal("process did not exit in time")
		return 0
	}
}

func TestProcessServesWSAndShutsDownWithinOneSecond(t *testing.T) {
	const token = "process-token-0123456789abcdef"
	logPath := t.TempDir() + "/logs/runtime.log"
	cmd, _ := helperCommand(t, map[string]string{"KOHARU_RUNTIME_TOKEN": token}, "--listen", "127.0.0.1:0", "--log-file", logPath)
	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatalf("stdout pipe: %v", err)
	}
	var stderr strings.Builder
	cmd.Stderr = &stderr
	if err := cmd.Start(); err != nil {
		t.Fatalf("start: %v", err)
	}
	t.Cleanup(func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
	})
	reader := bufio.NewReader(stdoutPipe)
	info, _ := readReadyLine(t, reader)
	if info.Port <= 0 || info.Runtime != version.Version || info.Protocol != 1 {
		t.Fatalf("ready info = %+v", info)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	wsURL := "ws://127.0.0.1:" + strconv.Itoa(info.Port) + "/ws"
	conn, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		t.Fatalf("dial: %v (stderr=%s)", err, stderr.String())
	}
	defer conn.CloseNow()
	write := func(id, msgType string, payload any) {
		data, err := protocol.Marshal(id, msgType, payload)
		if err != nil {
			t.Fatalf("marshal: %v", err)
		}
		if err := conn.Write(ctx, websocket.MessageText, data); err != nil {
			t.Fatalf("write %s: %v", msgType, err)
		}
	}
	read := func() protocol.Envelope {
		_, data, err := conn.Read(ctx)
		if err != nil {
			t.Fatalf("read: %v", err)
		}
		env, err := protocol.ParseEnvelope(data)
		if err != nil {
			t.Fatalf("parse: %v", err)
		}
		return env
	}
	write("h1", protocol.TypeHello, protocol.HelloPayload{Token: token, Runtime: version.Version, Protocol: 1})
	if reply := read(); reply.Type != protocol.TypeHelloOK || reply.ID != "h1" {
		t.Fatalf("hello reply = %+v", reply)
	}
	write("p1", protocol.TypePing, protocol.EmptyPayload{})
	if reply := read(); reply.Type != protocol.TypePong || reply.ID != "p1" {
		t.Fatalf("pong = %+v", reply)
	}
	write("d1", protocol.TypeDispatch, map[string]any{
		"anchor_ref": "q-1",
		"anchor":     map[string]any{"editor": "godot"},
		"question":   map[string]any{"text": "秘密问句不应进日志"},
		"context":    map[string]any{"editor_version": "4.7", "project_name": "Koharu"},
		"options":    map[string]any{"mode": "learn"},
	})
	reply := read()
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("dispatch reply = %+v", reply)
	}
	var errPayload protocol.ErrorPayload
	if err := json.Unmarshal(reply.Payload, &errPayload); err != nil || errPayload.Code != protocol.ErrUnavailable {
		t.Fatalf("dispatch error payload = %+v err=%v", errPayload, err)
	}

	write("", protocol.TypeShutdown, protocol.EmptyPayload{})
	elapsed := waitExit(t, cmd, 3*time.Second)
	if elapsed > time.Second {
		t.Fatalf("shutdown took %v, want <= 1s", elapsed)
	}
	rest, _ := io.ReadAll(reader)
	if len(rest) != 0 {
		t.Fatalf("stdout must contain only the ready line, extra=%q", rest)
	}
	logText := readOptionalFile(logPath)
	for _, want := range []string{"event=start", "event=ready", "event=shutdown_requested", "event=stop"} {
		if !strings.Contains(logText, want) {
			t.Errorf("runtime.log missing %q; got:\n%s", want, logText)
		}
	}
	for _, secret := range []string{token, "秘密问句"} {
		if strings.Contains(logText, secret) {
			t.Fatalf("runtime.log leaked %q:\n%s", secret, logText)
		}
	}
}

func TestListenRejectsNonLoopbackAddress(t *testing.T) {
	cmd, _ := helperCommand(t, map[string]string{"KOHARU_RUNTIME_TOKEN": "tok"}, "--listen", "0.0.0.0:0")
	var stdout, stderr strings.Builder
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err == nil {
		t.Fatal("binding a non-loopback address must fail")
	}
	if stdout.Len() != 0 {
		t.Fatalf("stdout must stay empty for invalid --listen, got %q", stdout.String())
	}
	if !strings.Contains(stderr.String(), "loopback") {
		t.Fatalf("stderr should explain loopback requirement, got %q", stderr.String())
	}
}

func TestWatchStdinEOFExitsCleanly(t *testing.T) {
	cmd, _ := helperCommand(t, map[string]string{"KOHARU_RUNTIME_TOKEN": "stdin-token"}, "--listen", "127.0.0.1:0", "--watch-stdin")
	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatalf("stdout pipe: %v", err)
	}
	stdinPipe, err := cmd.StdinPipe()
	if err != nil {
		t.Fatalf("stdin pipe: %v", err)
	}
	var stderr strings.Builder
	cmd.Stderr = &stderr
	if err := cmd.Start(); err != nil {
		t.Fatalf("start: %v", err)
	}
	t.Cleanup(func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
	})
	readReadyLine(t, bufio.NewReader(stdoutPipe))
	if err := stdinPipe.Close(); err != nil {
		t.Fatalf("close stdin: %v", err)
	}
	elapsed := waitExit(t, cmd, 3*time.Second)
	if elapsed > time.Second {
		t.Fatalf("stdin EOF exit took %v, want <= 1s", elapsed)
	}
}

func readOptionalFile(path string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return string(data)
}

func TestDiscoveryWriteFailureRefusesReadyLine(t *testing.T) {
	const token = "discovery-fail-token-abcdef"
	projectDir := t.TempDir()
	blocker := filepath.Join(t.TempDir(), "not-a-dir")
	if err := os.WriteFile(blocker, []byte("regular file"), 0o600); err != nil {
		t.Fatal(err)
	}
	seed, envMap := helperCommand(t, map[string]string{
		"KOHARU_RUNTIME_TOKEN": token,
		"KOHARU_PROJECT_DIR":   projectDir,
		"LOCALAPPDATA":         blocker,
		"XDG_STATE_HOME":       blocker,
		"HOME":                 blocker,
	}, "--listen", "127.0.0.1:0")
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, seed.Path, seed.Args[1:]...)
	cmd.Env = isolatedEnv(envMap)
	var stdout, stderr strings.Builder
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	var exitErr *exec.ExitError
	if !asExitError(err, &exitErr) || exitErr.ExitCode() != 1 {
		t.Fatalf("discovery write failure exit = %v (stderr=%s), want exit code 1", err, stderr.String())
	}
	if stdout.Len() != 0 || strings.Contains(stdout.String(), "KOHARU_READY") {
		t.Fatalf("stdout must stay empty (no ready line) on discovery failure, got %q", stdout.String())
	}
	if !strings.Contains(stderr.String(), "discovery") {
		t.Fatalf("stderr should mention discovery failure, got %q", stderr.String())
	}
	for _, secret := range []string{token, projectDir, blocker} {
		if strings.Contains(stderr.String(), secret) {
			t.Fatalf("stderr leaked %q: %s", secret, stderr.String())
		}
	}
}

func TestProcessDiscoveryAndEndToEndBridgeRoundTrip(t *testing.T) {
	const godotToken = "godot-ticket-token-0123456789abcdef"
	logPath := filepath.Join(t.TempDir(), "logs", "runtime.log")
	projectDir := t.TempDir()
	cmd, env := helperCommand(t, map[string]string{
		"KOHARU_RUNTIME_TOKEN": godotToken,
		"KOHARU_PROJECT_DIR":   projectDir,
	}, "--listen", "127.0.0.1:0", "--log-file", logPath)
	stdoutPipe, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatalf("stdout pipe: %v", err)
	}
	var stderr strings.Builder
	cmd.Stderr = &stderr
	if err := cmd.Start(); err != nil {
		t.Fatalf("start: %v", err)
	}
	t.Cleanup(func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
	})
	info, _ := readReadyLine(t, bufio.NewReader(stdoutPipe))

	dir, err := server.BridgeDiscoveryDir(goruntime.GOOS, testGetenvFrom(env))
	if err != nil {
		t.Fatalf("BridgeDiscoveryDir: %v", err)
	}
	discPath := filepath.Join(dir, "runtime-"+strconv.Itoa(cmd.Process.Pid)+".json")
	rawDisc, err := os.ReadFile(discPath)
	if err != nil {
		t.Fatalf("discovery file must exist before ready line is trusted (%s): %v (stderr=%s)", discPath, err, stderr.String())
	}
	var disc server.BridgeDiscovery
	if err := json.Unmarshal(rawDisc, &disc); err != nil {
		t.Fatalf("discovery json: %v", err)
	}
	if disc.Port != info.Port || disc.Bridge != 1 || disc.Runtime != version.Version || disc.PID != cmd.Process.Pid {
		t.Fatalf("discovery fields = %+v", disc)
	}
	if disc.ProjectDir != server.NormalizeProjectDir(projectDir) {
		t.Fatalf("discovery project_dir = %q, want %q", disc.ProjectDir, server.NormalizeProjectDir(projectDir))
	}
	if disc.Token == "" || disc.Token == godotToken {
		t.Fatalf("discovery token must be non-empty and distinct from KOHARU_RUNTIME_TOKEN")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	baseWS := "ws://127.0.0.1:" + strconv.Itoa(info.Port)

	// Godot 侧 /ws 握手。
	wsGodot, _, err := websocket.Dial(ctx, baseWS+"/ws", nil)
	if err != nil {
		t.Fatalf("dial /ws: %v", err)
	}
	defer wsGodot.CloseNow()
	writeEnv := func(c *websocket.Conn, id, typ string, payload any) {
		data, err := protocol.Marshal(id, typ, payload)
		if err != nil {
			t.Fatalf("marshal: %v", err)
		}
		if err := c.Write(ctx, websocket.MessageText, data); err != nil {
			t.Fatalf("write %s: %v", typ, err)
		}
	}
	readEnv := func(c *websocket.Conn) protocol.Envelope {
		_, data, err := c.Read(ctx)
		if err != nil {
			t.Fatalf("read: %v", err)
		}
		e, err := protocol.ParseEnvelope(data)
		if err != nil {
			t.Fatalf("parse: %v", err)
		}
		return e
	}
	writeEnv(wsGodot, "h1", protocol.TypeHello, protocol.HelloPayload{Token: godotToken, Runtime: version.Version, Protocol: 1})
	if e := readEnv(wsGodot); e.Type != protocol.TypeHelloOK {
		t.Fatalf("godot hello reply = %+v", e)
	}

	// 假 opencode 插件凭发现文件的桥 token 连 /bridge。
	wsBridge, _, err := websocket.Dial(ctx, baseWS+"/bridge", nil)
	if err != nil {
		t.Fatalf("dial /bridge: %v", err)
	}
	defer wsBridge.CloseNow()
	writeEnv(wsBridge, "bh", protocol.TypeHello, map[string]any{
		"token": disc.Token, "bridge": 1, "plugin_version": "0.1.0",
	})
	if e := readEnv(wsBridge); e.Type != protocol.TypeHelloOK {
		t.Fatalf("bridge hello reply = %+v", e)
	}

	// 问句从 /ws 进，经 /bridge ask 出去，answer 回来变成 result + session。
	writeEnv(wsGodot, "d1", protocol.TypeDispatch, map[string]any{
		"anchor_ref": "q-proc",
		"anchor":     map[string]any{"editor": "godot"},
		"question":   map[string]any{"text": "进程级问句内容"},
		"context":    map[string]any{"editor_version": "4.7", "project_name": "Koharu"},
		"options":    map[string]any{"mode": "learn"},
	})
	// /bridge 可能先收到 ping，循环到 ask。
	var askMsg protocol.Envelope
	for {
		e := readEnv(wsBridge)
		if e.Type == "ask" {
			askMsg = e
			break
		}
	}
	var askPayload struct {
		RequestID  string `json:"request_id"`
		Agent      string `json:"agent"`
		ProjectDir string `json:"project_dir"`
	}
	if err := json.Unmarshal(askMsg.Payload, &askPayload); err != nil {
		t.Fatalf("ask payload: %v", err)
	}
	if askPayload.Agent != "plan" || askPayload.ProjectDir != server.NormalizeProjectDir(projectDir) {
		t.Fatalf("ask payload = %+v", askPayload)
	}
	writeEnv(wsBridge, "", "answer", map[string]any{
		"request_id": askPayload.RequestID,
		"text":       `{"concept":"概念","where":"检查器","how":"开启","verify":"运行","next":"继续"}`,
		"finish":     "stop",
		"session_id": "ses_proc",
		"message_id": "msg_proc",
	})
	resEnv := readEnv(wsGodot)
	if resEnv.ID != "d1" || resEnv.Type != protocol.TypeResult {
		t.Fatalf("godot result = %+v", resEnv)
	}
	var result protocol.ResultPayload
	if err := json.Unmarshal(resEnv.Payload, &result); err != nil {
		t.Fatalf("result json: %v", err)
	}
	if result.Output.Kind != "explain" || result.Output.AnchorRef != "q-proc" ||
		result.Session == nil || result.Session.ID != "ses_proc" || result.Session.MessageID != "msg_proc" {
		t.Fatalf("result payload = %+v", result)
	}

	writeEnv(wsGodot, "", protocol.TypeShutdown, protocol.EmptyPayload{})
	elapsed := waitExit(t, cmd, 3*time.Second)
	if elapsed > time.Second {
		t.Fatalf("shutdown took %v, want <= 1s", elapsed)
	}
	if _, err := os.Stat(discPath); !os.IsNotExist(err) {
		t.Fatalf("discovery file should be removed on normal exit, stat err = %v", err)
	}
	logText := readOptionalFile(logPath)
	for _, secret := range []string{godotToken, disc.Token, "进程级问句内容", projectDir} {
		if secret != "" && strings.Contains(logText, secret) {
			t.Fatalf("runtime.log leaked %q:\n%s", secret, logText)
		}
	}
}
