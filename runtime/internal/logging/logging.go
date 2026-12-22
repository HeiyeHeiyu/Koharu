// Package logging 提供只记诊断元数据的结构化日志与 1 MiB × 3 份轮转写文件。
//
// 日志只接受调用方显式给出的元数据字段（id、耗时、错误码、生命周期事件等）；
// 令牌、问句、回答、代码片段、会话正文一律不传给本包。
package logging

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	// DefaultMaxBytes 是单个日志文件的上限（1 MiB）。
	DefaultMaxBytes = 1 << 20
	// DefaultBackups 是保留的备份份数：当前文件 + .1 + .2 共 3 份。
	DefaultBackups = 2
)

// Field 是日志行里的一个 key=value 元数据字段。
type Field struct {
	Key   string
	Value string
}

// Str 构造字符串字段。
func Str(key, value string) Field {
	return Field{Key: key, Value: value}
}

// Int 构造整数字段。
func Int(key string, value int64) Field {
	return Field{Key: key, Value: strconv.FormatInt(value, 10)}
}

// Logger 串行写结构化日志行：time=<RFC3339> level=info event=<event> key=value...
type Logger struct {
	mu  sync.Mutex
	w   io.Writer
	now func() time.Time
}

// New 创建写入 w 的日志器；w 为 nil 时丢弃输出。
func New(w io.Writer) *Logger {
	if w == nil {
		w = io.Discard
	}
	return &Logger{w: w, now: time.Now}
}

// SetClock 注入测试用时钟。
func (l *Logger) SetClock(now func() time.Time) {
	if now == nil {
		now = time.Now
	}
	l.mu.Lock()
	l.now = now
	l.mu.Unlock()
}

// Info 写一行 info 日志。event 与字段值都会做清洗：含空白、引号或控制字符时用 Go 引号转义。
func (l *Logger) Info(event string, fields ...Field) {
	var b strings.Builder
	l.mu.Lock()
	timestamp := l.now().UTC().Format(time.RFC3339)
	l.mu.Unlock()
	b.WriteString("time=")
	b.WriteString(timestamp)
	b.WriteString(" level=info event=")
	b.WriteString(cleanToken(event))
	for _, field := range fields {
		b.WriteByte(' ')
		b.WriteString(cleanToken(field.Key))
		b.WriteByte('=')
		b.WriteString(cleanToken(field.Value))
	}
	b.WriteByte('\n')
	l.mu.Lock()
	_, _ = io.WriteString(l.w, b.String())
	l.mu.Unlock()
}

func cleanToken(value string) string {
	if value == "" {
		return `""`
	}
	for _, r := range value {
		safe := (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') ||
			r == '.' || r == '_' || r == '-' || r == '/' || r == ':'
		if !safe {
			return strconv.Quote(value)
		}
	}
	return value
}

// RotatingWriter 按字节上限轮转日志文件：当前文件写满后依次改名为 .1、.2…，最多保留 backups 份备份。
type RotatingWriter struct {
	mu       sync.Mutex
	path     string
	maxBytes int64
	backups  int
	file     *os.File
	size     int64
}

// NewRotatingWriter 打开（或创建）path 并按现有大小继续计数；父目录不存在时自动创建。
func NewRotatingWriter(path string, maxBytes int64, backups int) (*RotatingWriter, error) {
	if maxBytes <= 0 {
		maxBytes = DefaultMaxBytes
	}
	if backups <= 0 {
		backups = DefaultBackups
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return nil, fmt.Errorf("logging: create log dir: %w", err)
	}
	file, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return nil, fmt.Errorf("logging: open log file: %w", err)
	}
	info, err := file.Stat()
	if err != nil {
		_ = file.Close()
		return nil, fmt.Errorf("logging: stat log file: %w", err)
	}
	return &RotatingWriter{path: path, maxBytes: maxBytes, backups: backups, file: file, size: info.Size()}, nil
}

// Write 写入 p；会越过上限时先轮转再写（单次写入本身超过上限时直接写入新文件，不再循环）。
func (w *RotatingWriter) Write(p []byte) (int, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.file == nil {
		return 0, os.ErrClosed
	}
	if w.size > 0 && w.size+int64(len(p)) > w.maxBytes {
		if err := w.rotateLocked(); err != nil {
			return 0, err
		}
	}
	n, err := w.file.Write(p)
	w.size += int64(n)
	return n, err
}

// Close 关闭当前日志文件。
func (w *RotatingWriter) Close() error {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.file == nil {
		return nil
	}
	err := w.file.Close()
	w.file = nil
	return err
}

func (w *RotatingWriter) rotateLocked() error {
	_ = w.file.Close()
	w.file = nil
	oldest := w.backupPath(w.backups)
	_ = os.Remove(oldest)
	for i := w.backups - 1; i >= 1; i-- {
		_ = os.Rename(w.backupPath(i), w.backupPath(i+1))
	}
	if err := os.Rename(w.path, w.backupPath(1)); err != nil && !os.IsNotExist(err) {
		return fmt.Errorf("logging: rotate current log: %w", err)
	}
	file, err := os.OpenFile(w.path, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return fmt.Errorf("logging: reopen log file: %w", err)
	}
	w.file = file
	w.size = 0
	return nil
}

func (w *RotatingWriter) backupPath(index int) string {
	return fmt.Sprintf("%s.%d", w.path, index)
}
