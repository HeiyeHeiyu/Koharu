package server

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestBridgeDiscoveryDirByPlatform(t *testing.T) {
	cases := []struct {
		name string
		goos string
		env  map[string]string
		want string
	}{
		{
			name: "windows localappdata",
			goos: "windows",
			env:  map[string]string{"LOCALAPPDATA": `C:\Users\u\AppData\Local`, "HOME": `C:\Users\u`},
			want: filepath.Join(`C:\Users\u\AppData\Local`, "koharu", "bridge"),
		},
		{
			name: "darwin application support",
			goos: "darwin",
			env:  map[string]string{"HOME": "/Users/u"},
			want: filepath.Join("/Users/u", "Library", "Application Support", "koharu", "bridge"),
		},
		{
			name: "linux xdg state home",
			goos: "linux",
			env:  map[string]string{"XDG_STATE_HOME": "/tmp/xdg/state", "HOME": "/home/u"},
			want: filepath.Join("/tmp/xdg/state", "koharu", "bridge"),
		},
		{
			name: "linux fallback home local state",
			goos: "linux",
			env:  map[string]string{"HOME": "/home/u"},
			want: filepath.Join("/home/u", ".local", "state", "koharu", "bridge"),
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			dir, err := BridgeDiscoveryDir(tc.goos, func(key string) string { return tc.env[key] })
			if err != nil {
				t.Fatalf("BridgeDiscoveryDir: %v", err)
			}
			if dir != tc.want {
				t.Fatalf("dir = %q, want %q", dir, tc.want)
			}
		})
	}

	for _, tc := range []struct {
		goos string
		env  map[string]string
	}{
		{"windows", map[string]string{"HOME": `C:\Users\u`}},
		{"darwin", map[string]string{}},
		{"linux", map[string]string{}},
	} {
		if _, err := BridgeDiscoveryDir(tc.goos, func(key string) string { return tc.env[key] }); err == nil {
			t.Fatalf("BridgeDiscoveryDir(%s) without required home env must fail", tc.goos)
		}
	}
}

func TestNormalizeProjectDir(t *testing.T) {
	cases := map[string]string{
		`D:\Godot\My Proj\`: "D:/Godot/My Proj",
		`D:\Godot\My Proj`:  "D:/Godot/My Proj",
		"C:/":               "C:/",
		"/":                 "/",
		"/home/u/proj/":     "/home/u/proj",
		"  /home/u/proj  ":  "/home/u/proj",
		"":                  "",
	}
	for in, want := range cases {
		if got := NormalizeProjectDir(in); got != want {
			t.Errorf("NormalizeProjectDir(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestWriteBridgeDiscoveryPermissionsContentAndCleanup(t *testing.T) {
	base := t.TempDir()
	dir := filepath.Join(base, "state", "koharu", "bridge")
	info := BridgeDiscovery{
		Port:       54321,
		Token:      "bridge-secret-token",
		Bridge:     1,
		Runtime:    "0.1.0",
		PID:        4242,
		ProjectDir: "/tmp/project",
	}
	path, err := WriteBridgeDiscovery(dir, info)
	if err != nil {
		t.Fatalf("WriteBridgeDiscovery: %v", err)
	}
	if filepath.Base(path) != "runtime-4242.json" {
		t.Fatalf("discovery file name = %q, want runtime-4242.json", filepath.Base(path))
	}
	if _, err := os.Stat(filepath.Join(base, "state")); err != nil {
		t.Fatalf("parent dir should exist: %v", err)
	}
	if runtime.GOOS != "windows" {
		if st, err := os.Stat(dir); err != nil || st.Mode().Perm() != 0o700 {
			t.Fatalf("dir perm = %v, err=%v, want 0700", permOf(st), err)
		}
		if st, err := os.Stat(path); err != nil || st.Mode().Perm() != 0o600 {
			t.Fatalf("file perm = %v, err=%v, want 0600", permOf(st), err)
		}
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read discovery file: %v", err)
	}
	var decoded map[string]any
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatalf("discovery JSON: %v", err)
	}
	if len(decoded) != 6 {
		t.Fatalf("discovery keys = %v, want exactly 6 fields", decoded)
	}
	if decoded["port"] != float64(54321) || decoded["token"] != "bridge-secret-token" ||
		decoded["bridge"] != float64(1) || decoded["runtime"] != "0.1.0" ||
		decoded["pid"] != float64(4242) || decoded["project_dir"] != "/tmp/project" {
		t.Fatalf("discovery content = %v", decoded)
	}

	// Rewriting the same pid replaces atomically and removes stale token; no temp leftovers.
	info.Token = "second-token"
	if _, err := WriteBridgeDiscovery(dir, info); err != nil {
		t.Fatalf("rewrite discovery: %v", err)
	}
	raw2, err := os.ReadFile(path)
	if err != nil || strings.Contains(string(raw2), "bridge-secret-token") {
		t.Fatalf("rewritten discovery should replace old token: %s err=%v", raw2, err)
	}
	entries, err := os.ReadDir(dir)
	if err != nil || len(entries) != 1 {
		t.Fatalf("dir entries = %v err=%v, want only the discovery file", entries, err)
	}

	if err := os.Remove(path); err != nil {
		t.Fatalf("remove discovery: %v", err)
	}
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatalf("discovery file should be gone after remove, err=%v", err)
	}
}

func TestMultipleDiscoveryFilesMatchByProjectDir(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "bridge")
	first := BridgeDiscovery{Port: 1111, Token: "tok-one", Bridge: 1, Runtime: "0.1.0", PID: 101, ProjectDir: "/proj/a"}
	second := BridgeDiscovery{Port: 2222, Token: "tok-two", Bridge: 1, Runtime: "0.1.0", PID: 102, ProjectDir: "/proj/b"}
	pathA, err := WriteBridgeDiscovery(dir, first)
	if err != nil {
		t.Fatal(err)
	}
	pathB, err := WriteBridgeDiscovery(dir, second)
	if err != nil {
		t.Fatal(err)
	}
	if pathA == pathB {
		t.Fatal("different pids must write different discovery files")
	}
	entries, err := os.ReadDir(dir)
	if err != nil || len(entries) != 2 {
		t.Fatalf("want 2 discovery files, got %v err=%v", entries, err)
	}

	// 模拟插件读取目录下文件并按自身 project_dir 匹配。
	for _, want := range []BridgeDiscovery{first, second} {
		found := false
		for _, e := range entries {
			raw, err := os.ReadFile(filepath.Join(dir, e.Name()))
			if err != nil {
				t.Fatal(err)
			}
			var got BridgeDiscovery
			if err := json.Unmarshal(raw, &got); err != nil {
				t.Fatal(err)
			}
			if got.ProjectDir == want.ProjectDir {
				found = true
				if got.Port != want.Port || got.Token != want.Token {
					t.Fatalf("matched wrong discovery record: %+v want %+v", got, want)
				}
			}
		}
		if !found {
			t.Fatalf("no discovery file matched project_dir %q", want.ProjectDir)
		}
	}

	if err := os.Remove(pathA); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(pathB); err != nil {
		t.Fatalf("removing one editor's discovery file must not remove another's: %v", err)
	}
}

func permOf(info os.FileInfo) os.FileMode {
	if info == nil {
		return 0
	}
	return info.Mode().Perm()
}
