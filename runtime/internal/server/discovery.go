package server

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"strings"
)

// BridgeDiscovery 是发现文件 runtime-<pid>.json 的内容（临时运行态，不进日志）。
type BridgeDiscovery struct {
	Port       int    `json:"port"`
	Token      string `json:"token"`
	Bridge     int    `json:"bridge"`
	Runtime    string `json:"runtime"`
	PID        int    `json:"pid"`
	ProjectDir string `json:"project_dir"`
}

// BridgeDiscoveryDir 按平台规则计算桥发现目录（Windows %LOCALAPPDATA%、
// macOS ~/Library/Application Support、Linux ${XDG_STATE_HOME:-$HOME/.local/state}）。
// 缺少必需的家目录环境变量时返回错误，绝不退化为相对目录写入。
func BridgeDiscoveryDir(goos string, getenv func(string) string) (string, error) {
	if getenv == nil {
		getenv = os.Getenv
	}
	switch goos {
	case "windows":
		base := strings.TrimSpace(getenv("LOCALAPPDATA"))
		if base == "" {
			return "", errors.New("discovery: LOCALAPPDATA is required on windows")
		}
		return filepath.Join(base, "koharu", "bridge"), nil
	case "darwin":
		home := strings.TrimSpace(getenv("HOME"))
		if home == "" {
			return "", errors.New("discovery: HOME is required on darwin")
		}
		return filepath.Join(home, "Library", "Application Support", "koharu", "bridge"), nil
	default:
		if xdg := strings.TrimSpace(getenv("XDG_STATE_HOME")); xdg != "" {
			return filepath.Join(xdg, "koharu", "bridge"), nil
		}
		home := strings.TrimSpace(getenv("HOME"))
		if home == "" {
			return "", errors.New("discovery: HOME or XDG_STATE_HOME is required")
		}
		return filepath.Join(home, ".local", "state", "koharu", "bridge"), nil
	}
}

// NormalizeProjectDir 与 Godot 侧 KoharuRuntimeHost.normalize_project_dir 对齐：
// 去首尾空白、反斜杠转正斜杠、简化路径段、去末尾斜杠（保留根 "/" 与盘符根 "C:/"）。
func NormalizeProjectDir(dir string) string {
	p := strings.ReplaceAll(strings.TrimSpace(dir), "\\", "/")
	if p == "" {
		return ""
	}
	cleaned := path.Clean(p)
	if len(cleaned) == 2 && cleaned[1] == ':' {
		return cleaned + "/"
	}
	for len(cleaned) > 1 && strings.HasSuffix(cleaned, "/") {
		cleaned = strings.TrimSuffix(cleaned, "/")
	}
	return cleaned
}

// WriteBridgeDiscovery 原子写出发现文件（目录 0700、文件 0600），返回完整路径供正常退出时删除。
// 调用方负责不要在日志中记录文件内容、token 或 project_dir。
func WriteBridgeDiscovery(dir string, info BridgeDiscovery) (string, error) {
	if dir == "" {
		return "", errors.New("discovery: directory is required")
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", fmt.Errorf("discovery: create directory: %w", err)
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		return "", fmt.Errorf("discovery: chmod directory: %w", err)
	}
	data, err := json.Marshal(info)
	if err != nil {
		return "", fmt.Errorf("discovery: marshal: %w", err)
	}
	name := "runtime-" + strconv.Itoa(info.PID) + ".json"
	finalPath := filepath.Join(dir, name)
	tmp, err := os.CreateTemp(dir, ".runtime-*.tmp")
	if err != nil {
		return "", fmt.Errorf("discovery: create temp file: %w", err)
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	if err := tmp.Chmod(0o600); err != nil {
		_ = tmp.Close()
		return "", fmt.Errorf("discovery: chmod temp file: %w", err)
	}
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		return "", fmt.Errorf("discovery: write temp file: %w", err)
	}
	if err := tmp.Close(); err != nil {
		return "", fmt.Errorf("discovery: close temp file: %w", err)
	}
	if err := os.Rename(tmpName, finalPath); err != nil {
		return "", fmt.Errorf("discovery: rename: %w", err)
	}
	if err := os.Chmod(finalPath, 0o600); err != nil {
		return "", fmt.Errorf("discovery: chmod final file: %w", err)
	}
	return finalPath, nil
}
