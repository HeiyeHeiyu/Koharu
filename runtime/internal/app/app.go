// Package app 装配运行时进程：参数解析、门票检查、日志、监听、就绪行与停机。
package app

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	goruntime "runtime"
	"sync"
	"syscall"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/server"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/version"
)

const (
	readyPrefix    = "KOHARU_READY "
	stopGrace      = 700 * time.Millisecond
	defaultListen  = "127.0.0.1:0"
	watchStdinFlag = "watch-stdin"
)

type readyLine struct {
	Port     int    `json:"port"`
	Runtime  string `json:"runtime"`
	Protocol int    `json:"protocol"`
}

// Options 是 app.Run 的装配参数（测试可注入任意实现）。
type Options struct {
	Program string
	Version string
	Adapter server.Adapter
	Args    []string
	Getenv  func(string) string
	Stdin   io.Reader
	Stdout  io.Writer
	Stderr  io.Writer
}

// Run 执行一次完整进程生命周期并返回退出码：0 正常停机、2 用法 / 门票错误、1 运行期错误。
func Run(opts Options) int {
	program := opts.Program
	if program == "" {
		program = version.DefaultProgram
	}
	semver := opts.Version
	if semver == "" {
		semver = version.Version
	}
	getenv := opts.Getenv
	if getenv == nil {
		getenv = os.Getenv
	}
	stdout := opts.Stdout
	if stdout == nil {
		stdout = os.Stdout
	}
	stderr := opts.Stderr
	if stderr == nil {
		stderr = os.Stderr
	}

	flags := flag.NewFlagSet(program, flag.ContinueOnError)
	flags.SetOutput(stderr)
	var showVersion bool
	var listenAddr string
	var logFile string
	var watchStdin bool
	flags.BoolVar(&showVersion, "version", false, "print version and exit")
	flags.StringVar(&listenAddr, "listen", defaultListen, "internal debug listen address")
	flags.StringVar(&logFile, "log-file", "", "rotating diagnostic log path")
	flags.BoolVar(&watchStdin, watchStdinFlag, false, "exit when stdin reaches EOF (parent watchdog)")
	if err := flags.Parse(opts.Args); err != nil {
		return 2
	}
	if showVersion {
		fmt.Fprintln(stdout, version.Line(program, semver))
		return 0
	}
	if !isLoopbackListen(listenAddr) {
		fmt.Fprintf(stderr, "%s: --listen must bind a loopback address (127.0.0.1 or ::1), got %q\n", program, listenAddr)
		return 2
	}

	token := getenv("KOHARU_RUNTIME_TOKEN")
	if token == "" {
		fmt.Fprintf(stderr, "%s: KOHARU_RUNTIME_TOKEN is required\n", program)
		return 2
	}

	var logWriter io.Writer = stderr
	if logFile != "" {
		rotating, err := logging.NewRotatingWriter(logFile, logging.DefaultMaxBytes, logging.DefaultBackups)
		if err != nil {
			fmt.Fprintf(stderr, "%s: %v\n", program, err)
			return 1
		}
		defer rotating.Close()
		logWriter = rotating
	}
	logger := logging.New(logWriter)
	logger.Info("start", logging.Str("version", semver), logging.Int("protocol", protocol.ProtocolVersion))

	listener, err := net.Listen("tcp", listenAddr)
	if err != nil {
		logger.Info("listen_failed")
		fmt.Fprintf(stderr, "%s: listen: %v\n", program, err)
		return 1
	}
	defer listener.Close()
	tcpAddr, ok := listener.Addr().(*net.TCPAddr)
	if !ok {
		logger.Info("listen_failed")
		return 1
	}

	shutdownCh := make(chan struct{})
	var shutdownOnce sync.Once
	triggerShutdown := func() {
		shutdownOnce.Do(func() { close(shutdownCh) })
	}
	projectDir := server.NormalizeProjectDir(getenv("KOHARU_PROJECT_DIR"))
	srv := server.New(server.Config{
		Token:          token,
		RuntimeVersion: semver,
		Adapter:        opts.Adapter, // nil 时 server.New 默认接 /bridge 桥适配器
		Logger:         logger,
		ProjectDir:     projectDir,
		OnShutdown:     triggerShutdown,
	})
	httpServer := &http.Server{Handler: srv.Handler()}
	serveErr := make(chan error, 1)
	go func() { serveErr <- httpServer.Serve(listener) }()

	// 发现文件在 KOHARU_READY 之前写好，保证插件拿到端口后去匹配时已能读到；
	// 正常退出删除，且绝不写发现文件 / token / project_dir 相关日志。
	discoveryPath := ""
	if projectDir != "" {
		dir, dirErr := server.BridgeDiscoveryDir(goruntime.GOOS, getenv)
		if dirErr == nil {
			discoveryPath, dirErr = server.WriteBridgeDiscovery(dir, server.BridgeDiscovery{
				Port:       tcpAddr.Port,
				Token:      srv.BridgeToken(),
				Bridge:     server.BridgeVersion,
				Runtime:    semver,
				PID:        os.Getpid(),
				ProjectDir: projectDir,
			})
		}
		if dirErr != nil {
			// 发现文件写不出 = 插件永远无法发现本桥：拒绝发 KOHARU_READY 并以退出码 1 失败，
			// 让宿主按启动失败停手提示，而不是表面 ready、后续提问永远 unavailable。
			// 不打发现文件日志；stderr 只给固定提示，不带路径 / project_dir / token。
			fmt.Fprintf(stderr, "%s: bridge discovery file could not be created\n", program)
			return 1
		}
		defer func() {
			if discoveryPath != "" {
				_ = os.Remove(discoveryPath)
			}
		}()
	}

	ready, err := json.Marshal(readyLine{Port: tcpAddr.Port, Runtime: semver, Protocol: protocol.ProtocolVersion})
	if err != nil {
		logger.Info("ready_failed")
		return 1
	}
	fmt.Fprintf(stdout, "%s%s\n", readyPrefix, ready)
	logger.Info("ready", logging.Int("port", int64(tcpAddr.Port)), logging.Str("runtime", semver))

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	defer signal.Stop(sigCh)
	go func() {
		select {
		case <-sigCh:
			triggerShutdown()
		case <-shutdownCh:
		}
	}()
	if watchStdin && opts.Stdin != nil {
		go func() {
			_, _ = io.Copy(io.Discard, opts.Stdin)
			triggerShutdown()
		}()
	}

	exitCode := 0
	select {
	case <-shutdownCh:
		logger.Info("stop_requested")
	case err := <-serveErr:
		if err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Info("serve_error")
			exitCode = 1
		}
		triggerShutdown()
	}
	srv.CloseConnections()
	ctx, cancel := context.WithTimeout(context.Background(), stopGrace)
	_ = httpServer.Shutdown(ctx)
	cancel()
	_ = listener.Close()
	logger.Info("stop")
	return exitCode
}

// isLoopbackListen 只允许回环监听地址（127.0.0.1 / ::1 等回环 IP），杜绝误绑外部网卡。
func isLoopbackListen(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return false
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}
