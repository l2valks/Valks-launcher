// VALKS FOREVER launcher bootstrapper. Own code, MIT.
// Downloads the launcher payload (UI scripts + assets + runtime patch) from the
// VALKS server at run time. No third-party/client binaries are embedded or
// distributed by this repository; the signed exe is built only from this source.
package main

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

const version = "V24"

// PayloadURL is set at build time (-ldflags "-X main.PayloadURL=https://.../payload.zip")
// or via valks-config.json next to the exe: {"payloadUrl": "https://.../payload.zip"}
var PayloadURL = ""

func fail(msg string) {
	if exe, err := os.Executable(); err == nil {
		_ = os.WriteFile(filepath.Join(filepath.Dir(exe), "VALKS-ERROR.txt"), []byte(msg), 0644)
	}
	os.Exit(1)
}

func payloadURL() string {
	if PayloadURL != "" {
		return PayloadURL
	}
	if exe, err := os.Executable(); err == nil {
		if b, err := os.ReadFile(filepath.Join(filepath.Dir(exe), "valks-config.json")); err == nil {
			var cfg map[string]string
			if json.Unmarshal(b, &cfg) == nil {
				return cfg["payloadUrl"]
			}
		}
	}
	return os.Getenv("VALKS_PAYLOAD_URL")
}

func main() {
	base := os.Getenv("LOCALAPPDATA")
	if base == "" {
		home, _ := os.UserHomeDir()
		base = filepath.Join(home, "AppData", "Local")
	}
	root := filepath.Join(base, "VALKS", "Launcher")
	marker := filepath.Join(root, ".version")
	need := true
	if b, err := os.ReadFile(marker); err == nil && strings.TrimSpace(string(b)) == version {
		if _, err := os.Stat(filepath.Join(root, "VALKS-LAUNCHER.ps1")); err == nil {
			need = false
		}
	}
	if need {
		url := payloadURL()
		if url == "" {
			fail("payloadUrl is not configured (valks-config.json)")
		}
		client := &http.Client{Timeout: 10 * time.Minute}
		resp, err := client.Get(url)
		if err != nil {
			fail(err.Error())
		}
		data, err := io.ReadAll(resp.Body)
		resp.Body.Close()
		if err != nil || resp.StatusCode != 200 {
			fail("payload download failed")
		}
		if err := extract(root, data); err != nil {
			fail(err.Error())
		}
		_ = os.WriteFile(marker, []byte(version), 0644)
	}
	ps := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	if _, err := os.Stat(ps); err != nil {
		ps = "powershell.exe"
	}
	cmd := exec.Command(ps, "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", filepath.Join(root, "VALKS-LAUNCHER.ps1"))
	cmd.Dir = root
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000} // CREATE_NO_WINDOW
	if err := cmd.Start(); err != nil {
		fail(err.Error())
	}
}

func extract(root string, payload []byte) error {
	r, err := zip.NewReader(bytes.NewReader(payload), int64(len(payload)))
	if err != nil {
		return err
	}
	for _, f := range r.File {
		name := filepath.Clean(f.Name)
		if strings.HasPrefix(name, "..") {
			continue
		}
		dst := filepath.Join(root, name)
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(dst, 0755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(dst), 0755); err != nil {
			return err
		}
		rc, err := f.Open()
		if err != nil {
			return err
		}
		out, err := os.OpenFile(dst, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0644)
		if err != nil {
			rc.Close()
			continue // locked file (launcher already running) - keep existing
		}
		_, err = io.Copy(out, rc)
		out.Close()
		rc.Close()
		if err != nil {
			return err
		}
	}
	return nil
}
