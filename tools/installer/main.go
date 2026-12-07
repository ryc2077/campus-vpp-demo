// 校园虚拟电厂 Demo 安装器（Windows）。
//
// 用途：比赛平台只允许上传 <40MB 的单个文件，本安装器（内嵌 xz 压缩后的
// Godot 引擎模板，约 23MB）总体积 <40MB。双击后：
//  1. 检查 %LOCALAPPDATA%\CampusVPPDemo 下是否已有资源包 campus-vpp-demo.pck
//     且 SHA-256 对得上，对得上就跳过下载；
//  2. 否则先给每个下载源测速 5 秒（并发，只拉一段算吞吐），选最快的源下载
//     资源包（带进度、断点续传、失败自动换下一个源、下载完验 SHA-256）；
//  3. 解压内嵌的引擎模板，写出 campus-vpp-demo.exe；
//  4. 启动模拟（campus-vpp-demo.exe 与 campus-vpp-demo.pck 同目录，
//     Godot 会自动加载同名 .pck，无需改游戏代码）。
// 重复双击不再重复下载。无需管理员权限，不依赖 Python/.NET。
//
// 为什么要测速：GitHub Release 直连（github.com / objects.githubusercontent.com）
// 在国内经常慢到下不动，所以默认走 GitHub 加速代理（gh-proxy），直连只放
// 最后兜底。测速在评委电脑上现场做，哪个源快就用哪个。
package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/ulikunitz/xz"
)

//go:embed template.xz
var templateXZ []byte

const (
	// 资源包在 Release 里的相对路径；各镜像源都是在这个前面加前缀。
	pckRelPath = "ryc2077/campus-vpp-demo/releases/download/v2026.12.07-perf/campus-vpp-demo.pck"
	// 资源包期望值（从瘦身版 exe 截出，commit ca639d10，2026-12-06 实测）。
	pckSHA256 = "4648a43e6c9c974be8ced36c77865854d9cd47f909e5827a67a7c35e8799d1d4"
	pckSize   = 142078320
	// 引擎模板期望值（exe 前 97,496,576 字节，commit ca639d10）。
	templateSHA256 = "a5dea8da15b9cd79872cf50ce28143f35a78e664d047519a06047491088356d3"

	exeName = "campus-vpp-demo.exe"
	pckName = "campus-vpp-demo.pck"

	// 每个源测速的最长读取时间（用户要求 5 秒）。
	speedTestDuration = 5 * time.Second
	// 测速时只拉前 8MB 就够算吞吐；跑满 5 秒或拉完即停。
	speedTestProbeSize = 8 << 20
	// 单个源一次下载尝试的最长总时间；超时换下一个源（断点保留）。
	downloadAttemptTimeout = 10 * time.Minute
	// 下载中连续 60 秒收不到数据就判定卡死，换下一个源。
	downloadStallTimeout = 60 * time.Second
)

// pckSources 是资源包的下载源：前面是 GitHub 加速代理（国内能用才放进来），
// 最后是 GitHub 直连兜底。下载前会实测排序，所以这里的顺序只影响测速
// 结果相同时的先后。
// 实测（2026-12-07，GitHub runner 全量下载 + SHA 校验）：
//   gh-proxy.org 40.0MB/s ✓、gh-proxy.com 27.6MB/s ✓、ghfast.top 2.8MB/s ✓、
//   ghproxy.net 能下但慢（392KB/s，偶发 502，留着当候选）；mirror.ghproxy.com、
//   gitmirror、ghps.cc（403）、gh.llkk.cc（522）、gh.bugkiller.top、ghproxy.cn、
//   ghproxy.cc、gh.ddlc.top（429）、gh.b52m.cn、gh.jiasu.in、ghfile.geekertao.top
//   （429）、mirrors.chenby.cn 全挂，已剔除。
//   jsDelivr 走不通：它只给 git 里提交的文件加速，.pck 是 Release 资产
//   不在 git 里（142MB 也超 GitHub 单文件 100MB 上限，根本提交不进去）。
var pckSources = []string{
	"https://gh-proxy.org/https://github.com/" + pckRelPath,
	"https://gh-proxy.com/https://github.com/" + pckRelPath,
	"https://ghfast.top/https://github.com/" + pckRelPath,
	"https://ghproxy.net/https://github.com/" + pckRelPath,
	"https://github.com/" + pckRelPath,
}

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
		if err := downloadPCK(pckPath); err != nil {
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
		fmt.Println("模拟程序已存在，跳过解压。")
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

	// 3. 启动模拟（不等待退出）。
	fmt.Println("正在启动模拟…")
	cmd := exec.Command(exePath)
	cmd.Dir = dir
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("启动模拟失败：%w", err)
	}
	fmt.Println("模拟已启动，安装器退出。")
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

// sourceHost 取 URL 的 host（去掉 gh-proxy 前缀后剩下的不算），只用来打印。
func sourceHost(url string) string {
	rest := strings.TrimPrefix(url, "https://")
	if i := strings.Index(rest, "/"); i >= 0 {
		return rest[:i]
	}
	return rest
}

type speedResult struct {
	url string
	bps float64
	err error
}

// measureSpeed 给一个源测速：并发拉前 8MB，最多读 speedTestDuration，
// 返回实测吞吐（字节/秒）。读满 5 秒或拉完即停；连接失败、HTTP 错误、
// 5 秒内一个字节都没收到都算失败。
func measureSpeed(url string) speedResult {
	ctx, cancel := context.WithTimeout(context.Background(), speedTestDuration+2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return speedResult{url: url, err: err}
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	req.Header.Set("Range", fmt.Sprintf("bytes=0-%d", speedTestProbeSize-1))
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return speedResult{url: url, err: err}
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusPartialContent {
		return speedResult{url: url, err: fmt.Errorf("HTTP %s", resp.Status)}
	}
	deadline := time.Now().Add(speedTestDuration)
	var n int64
	buf := make([]byte, 1<<20)
	start := time.Now()
	for time.Now().Before(deadline) && n < speedTestProbeSize {
		// 剩下的测速时间不多了就别死等一个慢读。
		remaining := time.Until(deadline)
		if remaining <= 0 {
			break
		}
		m, rerr := resp.Body.Read(buf)
		if m > 0 {
			n += int64(m)
		}
		if rerr != nil {
			break
		}
	}
	elapsed := time.Since(start).Seconds()
	if n == 0 {
		return speedResult{url: url, err: fmt.Errorf("5 秒内没有收到数据")}
	}
	if elapsed <= 0 {
		elapsed = 0.001
	}
	return speedResult{url: url, bps: float64(n) / elapsed}
}

// rankSources 并发给所有源测速，返回按实测吞吐从快到慢排好的可用源。
// 一个都测不出来时返回错误（调用方再兜底直连试一次）。
func rankSources() ([]string, error) {
	fmt.Printf("正在给 %d 个下载源测速（每个源最多 %s）…\n", len(pckSources), speedTestDuration)
	results := make(chan speedResult, len(pckSources))
	var wg sync.WaitGroup
	for _, url := range pckSources {
		wg.Add(1)
		go func(u string) {
			defer wg.Done()
			results <- measureSpeed(u)
		}(url)
	}
	wg.Wait()
	close(results)
	var ranked []speedResult
	for r := range results {
		if r.err != nil {
			fmt.Printf("  %s：测速失败（%v）\n", sourceHost(r.url), r.err)
			continue
		}
		fmt.Printf("  %s：%.2f MB/s\n", sourceHost(r.url), r.bps/1048576)
		ranked = append(ranked, r)
	}
	if len(ranked) == 0 {
		return nil, fmt.Errorf("所有下载源测速都失败了（请检查网络后重试）")
	}
	sort.Slice(ranked, func(i, j int) bool { return ranked[i].bps > ranked[j].bps })
	fmt.Printf("用最快的源下载：%s（%.2f MB/s）\n", sourceHost(ranked[0].url), ranked[0].bps/1048576)
	urls := make([]string, len(ranked))
	for i, r := range ranked {
		urls[i] = r.url
	}
	return urls, nil
}

// downloadPCK 先测速排序，再按顺序挨个源下载：断点续传（各源内容相同，
// 换源也能接着已下载的部分继续），失败自动换下一个源；下完验大小。
func downloadPCK(dest string) error {
	sources, err := rankSources()
	if err != nil {
		// 测速全挂也别直接放弃：直连再试一次，说不定只是测速被拦了。
		fmt.Printf("测速失败：%v，改用 GitHub 直连再试一次…\n", err)
		sources = []string{"https://github.com/" + pckRelPath}
	}
	var lastErr error
	for i, url := range sources {
		if i > 0 {
			fmt.Printf("换下一个源：%s\n", sourceHost(url))
		}
		if err := downloadOnce(url, dest); err == nil {
			return nil
		} else {
			lastErr = err
			fmt.Printf("下载失败：%v\n", err)
		}
	}
	return fmt.Errorf("所有下载源都失败了，最后一次错误：%w", lastErr)
}

// stallReader 在底层 reader 连续 downloadStallTimeout 没返回数据时
// 取消整个请求，避免在卡死的连接上一直等。
type stallReader struct {
	rc     io.ReadCloser
	cancel context.CancelFunc
	mu     sync.Mutex
	last   time.Time
	done   chan struct{}
}

func newStallReader(rc io.ReadCloser, cancel context.CancelFunc) *stallReader {
	s := &stallReader{rc: rc, cancel: cancel, last: time.Now(), done: make(chan struct{})}
	go s.watch()
	return s
}

func (s *stallReader) watch() {
	t := time.NewTicker(5 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-s.done:
			return
		case <-t.C:
			s.mu.Lock()
			idle := time.Since(s.last)
			s.mu.Unlock()
			if idle > downloadStallTimeout {
				s.cancel()
				return
			}
		}
	}
}

func (s *stallReader) Read(p []byte) (int, error) {
	n, err := s.rc.Read(p)
	if n > 0 {
		s.mu.Lock()
		s.last = time.Now()
		s.mu.Unlock()
	}
	return n, err
}

func (s *stallReader) Close() error {
	close(s.done)
	return s.rc.Close()
}

// downloadOnce 从一个源下载（支持断点续传），返回 nil 表示下完且大小对。
func downloadOnce(url, dest string) error {
	tmp := dest + ".tmp"
	var start int64
	if fi, err := os.Stat(tmp); err == nil {
		start = fi.Size()
		if start >= pckSize {
			// 残留的 tmp 已经够大了，先清掉重下，避免把坏尾巴当宝。
			os.Remove(tmp)
			start = 0
		} else if start > 0 {
			fmt.Printf("断点续传：已下载 %.1f MB，继续下载…\n", float64(start)/1048576)
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), downloadAttemptTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	if start > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", start))
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if start > 0 && resp.StatusCode == http.StatusOK {
		// 源不支持 Range，返回了全文：从头下。
		fmt.Println("该源不支持断点续传，从头下载…")
		start = 0
	} else if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusPartialContent {
		return fmt.Errorf("HTTP %s", resp.Status)
	}
	var out *os.File
	if start > 0 {
		out, err = os.OpenFile(tmp, os.O_WRONLY|os.O_APPEND, 0o666)
	} else {
		out, err = os.Create(tmp)
	}
	if err != nil {
		return err
	}
	body := newStallReader(resp.Body, cancel)
	written := start
	buf := make([]byte, 1<<20)
	startTime := time.Now()
	lastPct := -1
	for {
		n, rerr := body.Read(buf)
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
					time.Since(startTime).Round(time.Second))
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
	body.Close()
	if err := out.Close(); err != nil {
		return err
	}
	if written != pckSize {
		return fmt.Errorf("下载不完整：收到 %d 字节，期望 %d 字节（断点已保留，重跑可续传）", written, pckSize)
	}
	return os.Rename(tmp, dest)
}

// extractTemplate 把内嵌的 template.xz 解压写出为模拟程序 exe。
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
