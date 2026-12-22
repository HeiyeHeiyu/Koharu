package logging

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestLoggerWritesStructuredSingleLine(t *testing.T) {
	var buf bytes.Buffer
	logger := New(&buf)
	logger.SetClock(func() time.Time {
		return time.Date(2026, 12, 23, 5, 30, 0, 0, time.UTC)
	})
	logger.Info("request_end", Str("id", "r-1"), Int("duration_ms", 12), Str("note", "line1\nline2 token=secret"))

	out := buf.String()
	if strings.Count(out, "\n") != 1 {
		t.Fatalf("log entry must be one line, got %q", out)
	}
	for _, want := range []string{
		"time=2026-12-23T05:30:00Z",
		"level=info",
		"event=request_end",
		"id=r-1",
		"duration_ms=12",
		`note="line1\nline2 token=secret"`,
	} {
		if !strings.Contains(out, want) {
			t.Errorf("log line %q missing %q", out, want)
		}
	}
}

func TestLoggerSanitizesEmptyAndSpecialValues(t *testing.T) {
	var buf bytes.Buffer
	logger := New(&buf)
	logger.SetClock(func() time.Time { return time.Unix(0, 0).UTC() })
	logger.Info("bad\nevent", Str("empty", ""), Str("quoted", `a"b`))
	out := buf.String()
	if strings.Count(out, "\n") != 1 {
		t.Fatalf("event name must be sanitized into one line, got %q", out)
	}
	if !strings.Contains(out, `event="bad\nevent"`) {
		t.Errorf("event should be quoted, got %q", out)
	}
	if !strings.Contains(out, `empty=""`) || !strings.Contains(out, `quoted="a\"b"`) {
		t.Errorf("special values should be quoted, got %q", out)
	}
}

func readFile(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read %s: %v", path, err)
	}
	return string(data)
}

func exists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}

func TestRotatingWriterKeepsBoundedGenerations(t *testing.T) {
	path := filepath.Join(t.TempDir(), "logs", "runtime.log")
	writer, err := NewRotatingWriter(path, 16, 2)
	if err != nil {
		t.Fatalf("NewRotatingWriter: %v", err)
	}
	steps := []struct {
		write string
		want  string
		want1 string
		want2 string
	}{
		{"1234567890", "1234567890", "", ""},
		{"abcdefghij", "abcdefghij", "1234567890", ""},
		{"ABCDEFGHIJ", "ABCDEFGHIJ", "abcdefghij", "1234567890"},
		{"klmnopqrst", "klmnopqrst", "ABCDEFGHIJ", "abcdefghij"},
	}
	for _, step := range steps {
		if _, err := writer.Write([]byte(step.write)); err != nil {
			t.Fatalf("Write: %v", err)
		}
		if got := readFile(t, path); got != step.want {
			t.Fatalf("current = %q, want %q", got, step.want)
		}
		if step.want1 == "" {
			if exists(path + ".1") {
				t.Fatal("unexpected .1 after first write")
			}
		} else if got := readFile(t, path+".1"); got != step.want1 {
			t.Fatalf(".1 = %q, want %q", got, step.want1)
		}
		if step.want2 == "" {
			if exists(path + ".2") {
				t.Fatal("unexpected .2 on this step")
			}
		} else if got := readFile(t, path+".2"); got != step.want2 {
			t.Fatalf(".2 = %q, want %q", got, step.want2)
		}
	}
	if exists(path + ".3") {
		t.Fatal("must never create .3 with backups=2")
	}
	if err := writer.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
}

func TestRotatingWriterReopensExistingFileSize(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "runtime.log")
	if err := os.WriteFile(path, []byte("0123456789"), 0o644); err != nil {
		t.Fatalf("seed file: %v", err)
	}
	writer, err := NewRotatingWriter(path, 12, 2)
	if err != nil {
		t.Fatalf("NewRotatingWriter: %v", err)
	}
	defer writer.Close()
	if _, err := writer.Write([]byte("abc")); err != nil {
		t.Fatalf("Write: %v", err)
	}
	if got := readFile(t, path); got != "abc" {
		t.Fatalf("current = %q, want abc", got)
	}
	if got := readFile(t, path+".1"); got != "0123456789" {
		t.Fatalf(".1 = %q, want seeded content", got)
	}
}

func TestRotatingWriterSingleOversizedWriteThenRotates(t *testing.T) {
	path := filepath.Join(t.TempDir(), "runtime.log")
	writer, err := NewRotatingWriter(path, 8, 2)
	if err != nil {
		t.Fatalf("NewRotatingWriter: %v", err)
	}
	defer writer.Close()
	if _, err := writer.Write([]byte("0123456789abcdefghij")); err != nil {
		t.Fatalf("Write: %v", err)
	}
	if exists(path + ".1") {
		t.Fatal("first oversized write must not rotate an empty file")
	}
	if got := readFile(t, path); got != "0123456789abcdefghij" {
		t.Fatalf("current = %q", got)
	}
	if _, err := writer.Write([]byte("next")); err != nil {
		t.Fatalf("Write: %v", err)
	}
	if got := readFile(t, path+".1"); got != "0123456789abcdefghij" {
		t.Fatalf(".1 = %q, want oversized content", got)
	}
	if got := readFile(t, path); got != "next" {
		t.Fatalf("current = %q, want next", got)
	}
}
