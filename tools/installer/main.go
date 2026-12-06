// 校园虚拟电厂 Demo 安装器（Windows）。
//
// 用途：比赛平台只允许上传 <40MB 的单个文件，本安装器（内嵌 xz 压缩后的
// Godot 引擎模板，约 23MB）总体积 <40MB。双击后：
//  1. 检查 %LOCALAPPDATA%\CampusVPPDemo 下是否已有资源包 campus-vpp-demo.pck
//     且 SHA-256 对得上，对得上就跳过下载；
//  2. 否则从 GitHub Release 下载资源包（带进度、失败重试、下载完验 SHA-256）；
//  3. 解压内嵌的引擎模板，写出 campus-vpp-demo.exe；
//  4. 启动游戏（campus-vpp-demo.exe 与 campus-vpp-demo.pck 同目录，
//     Godot 会自动加载同名 .pck，无需改游戏代码）。
// 重复双击不再重复下载。无需管理员权限，不依赖 Python/.NET。
package main

import (
	"bytes"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"time"

	"github.com/ulikunitz/xz"
)

//go:embed template.xz
var templateXZ []byte

const (
	// 资源包下载地址（GitHub Release v2026.12.06-slim 上的新资产）。
	pckURL = "https://github.com/ryc2077/campus-vpp-demo/releases/download/v2026.12.06-slim/campus-vpp-demo.pck"
	// 资源包期望值（从瘦身版 exe 截出，commit ca639d10，2026-12-06 实测）。
	pckSHA256 = "25ae008daaf83ac03d5666bcd7fe62f0c1ddf1eed66a6137e6292f5f821ba5e9"
	pckSize   = 142073600
	// 引擎模板期望值（exe 前 97,496,576 字节，commit ca639d10）。
	templateSHA256 = "a5dea8da15b9cd79872cf50ce28143f35a78e664d047519a06047491088356d3"

	exeName = "campus-vpp-demo.exe"
	pckName = "campus-vpp-demo.pck"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintf(os.Stderr, "\n安装失败：%v\n", err)
		pauseOnError()
		os.Exit(1)
	}
}

func run() error {
	dir, err := installDir()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	fmt.Printf("校园虚拟电厂 Demo 安装器\n安装目录：%s\n\n", dir)
	exePath := filepath.Join(dir, exeName)
	pckPath := filepath.Join(dir, pckName)

	// 1. 资源包：已存在且 SHA 对得上就跳过下载。
	needDownload := true
	if sum, err := fileSHA256(pckPath); err == nil {
		if sum == pckSHA256 {
			fmt.Println("资源包已存在且校验通过，跳过下载。")
			needDownload = false
		} else {
			fmt.Println("资源包已存在但校验不通过，重新下载。")
		}
	} else {
		fmt.Println("资源包不存在，开始下载（约 135MB）…")
	}
	if needDownload {
		if err := downloadPCK(pckURL, pckPath); err != nil {
			return err
		}
		sum, err := fileSHA256(pckPath)
		if err != nil {
			return err
		}
		if sum != pckSHA256 {
			return fmt.Errorf("资源包校验失败：SHA-256 不符（请检查网络或重新运行安装器）")
		}
		fmt.Println("资源包校验通过。")
	}

	// 2. 引擎：已存在且 SHA 对得上就跳过解压。
	needExtract := true
	if sum, err := fileSHA256(exePath); err == nil && sum == templateSHA256 {
		fmt.Println("游戏程序已存在，跳过解压。")
		needExtract = false
	}
	if needExtract {
		fmt.Println("正在解压引擎…")
		if err := extractTemplate(exePath); err != nil {
			return err
		}
		sum, err := fileSHA256(exePath)
		if err != nil {
			return err
		}
		if sum != templateSHA256 {
			return fmt.Errorf("引擎解压后校验失败")
		}
		fmt.Println("引擎已就绪。")
	}

	// 3. 启动游戏（不等待退出）。
	fmt.Println("正在启动游戏…")
	cmd := exec.Command(exePath)
	cmd.Dir = dir
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("启动游戏失败：%w", err)
	}
	fmt.Println("游戏已启动，安装器退出。")
	return nil
}

// installDir 返回安装目录：优先 %LOCALAPPDATA%\CampusVPPDemo（用户可写，
// 无需管理员权限）；取不到时回退到安装器所在目录。
func installDir() (string, error) {
	if local := os.Getenv("LOCALAPPDATA"); local != "" {
		return filepath.Join(local, "CampusVPPDemo"), nil
	}
	exe, err := os.Executable()
	if err != nil {
		return "", fmt.Errorf("无法确定安装目录：%w", err)
	}
	return filepath.Dir(exe), nil
}

func fileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// downloadPCK 下载资源包，最多 3 次尝试，带进度显示。
func downloadPCK(url, dest string) error {
	var lastErr error
	for attempt := 1; attempt <= 3; attempt++ {
		if attempt > 1 {
			fmt.Printf("第 %d 次重试…\n", attempt)
			time.Sleep(2 * time.Second)
		}
		if err := downloadOnce(url, dest); err == nil {
			return nil
		} else {
			lastErr = err
			fmt.Printf("下载失败：%v\n", err)
		}
	}
	return lastErr
}

func downloadOnce(url, dest string) error {
	tmp := dest + ".tmp"
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("HTTP %s", resp.Status)
	}
	out, err := os.Create(tmp)
	if err != nil {
		return err
	}
	var written int64
	buf := make([]byte, 1<<20)
	start := time.Now()
	lastPct := -1
	for {
		n, rerr := resp.Body.Read(buf)
		if n > 0 {
			if _, werr := out.Write(buf[:n]); werr != nil {
				out.Close()
				return werr
			}
			written += int64(n)
			pct := int(written * 100 / pckSize)
			if pct != lastPct && pct%5 == 0 {
				lastPct = pct
				fmt.Printf("\r下载进度：%d%%（%.1f MB / %.1f MB，用时 %s）",
					pct, float64(written)/1048576, float64(pckSize)/1048576,
					time.Since(start).Round(time.Second))
			}
		}
		if rerr != nil {
			if rerr == io.EOF {
				break
			}
			out.Close()
			return rerr
		}
	}
	fmt.Println()
	if err := out.Close(); err != nil {
		return err
	}
	if written != pckSize {
		os.Remove(tmp)
		return fmt.Errorf("下载不完整：收到 %d 字节，期望 %d 字节", written, pckSize)
	}
	return os.Rename(tmp, dest)
}

// extractTemplate 把内嵌的 template.xz 解压写出为游戏 exe。
func extractTemplate(dest string) error {
	r, err := xz.NewReader(bytes.NewReader(templateXZ))
	if err != nil {
		return err
	}
	out, err := os.Create(dest)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, r); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

// pauseOnError 只在交互式终端（双击运行）下等用户按 Enter 再退出，
// 非交互环境（CI）下不等待，避免卡住。
func pauseOnError() {
	if fi, err := os.Stdin.Stat(); err == nil && fi.Mode()&os.ModeCharDevice != 0 {
		fmt.Println("按 Enter 键退出…")
		fmt.Scanln()
	}
}
