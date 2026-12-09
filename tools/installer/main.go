// 校园虚拟电厂 Demo 安装器（Windows）。
//
// 用途：比赛平台只允许上传 <40MB 的单个文件，本安装器（内嵌 xz 压缩后的
// Godot 引擎模板，约 23MB）总体积 <40MB。双击后：
//  1. 检查 %LOCALAPPDATA%\CampusVPPDemo 下是否已有资源包 campus-vpp-demo.pck
//     且 SHA-256 对得上，对得上就跳过下载；
//  2. 否则从 Cloudflare R2（自定义域名 vpp.2050.de5.net）下载资源包
//     （8 线程并行分段下载、带进度、断点续传、失败自动重试、下载完验 SHA-256）；
//     断点续传先拿 sidecar（campus-vpp-demo.pck.meta，记服务器 ETag/大小）
//     跟服务器 HEAD 比对：对不上就删掉旧断点从头下，旧包的半截绝不会续到新包上；
//  3. 解压内嵌的引擎模板，写出 campus-vpp-demo.exe；
//  4. 启动模拟（campus-vpp-demo.exe 与 campus-vpp-demo.pck 同目录，
//     Godot 会自动加载同名 .pck，无需改游戏代码）。
//
// 重复双击不再重复下载。无需管理员权限，不依赖 Python/.NET。
//
// 为什么用 R2：GitHub Release 直连在国内经常慢到下不动，加速代理也不稳；
// 资源包改放到 Cloudflare R2（自定义域名 vpp.2050.de5.net），国内直连，
// 流出流量免费。单源，不测速。
package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/ulikunitz/xz"
)

//go:embed template.xz
var templateXZ []byte

const (
	// 资源包下载地址：Cloudflare R2 自定义域名直链（桶 vpp，公开读）。
	pckURL = "https://vpp.2050.de5.net/campus-vpp-demo.pck"
	// 资源包期望值（v2026.12.07-perf 的 .pck，2026-12-08 实测）。
	pckSHA256 = "2f756a4c893d66253f50fcf7b6899234be5e3c2d973d11eefc5860ad631fc757"
	pckSize   = 142078448
	// 引擎模板期望值（exe 前 97,496,576 字节，commit ca639d10）。
	templateSHA256 = "a5dea8da15b9cd79872cf50ce28143f35a78e664d047519a06047491088356d3"

	exeName = "campus-vpp-demo.exe"
	pckName = "campus-vpp-demo.pck"

	// 并行下载的分段数（每段一个 Range 请求，失败只重下没完成的那段）。
	downloadSegments = 8
	// 单次下载尝试的最长总时间；超时断点保留，下次重试接着下。
	downloadAttemptTimeout = 10 * time.Minute
	// 下载中连续 60 秒收不到数据就判定卡死，断点保留，下次重试接着下。
	downloadStallTimeout = 60 * time.Second
	// 单源失败后的重试次数（每次重试都断点续传）。
	downloadMaxAttempts = 3
)

const (
	tmpSuffix  = ".tmp"
	metaSuffix = ".meta"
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

// sourceHost 取 URL 的 host，只用来打印。
func sourceHost(url string) string {
	rest := strings.TrimPrefix(url, "https://")
	if i := strings.Index(rest, "/"); i >= 0 {
		return rest[:i]
	}
	return rest
}

// pckMeta 是断点续传的 sidecar（与 .pck 同目录的 JSON 文件）：记录本次
// 下载对应的服务器 ETag、大小与期望 SHA，以及已完成的分段编号。
// 下次启动时先拿它跟服务器 HEAD 的结果比对：对不上就删掉旧断点从头下，
// 旧包的半截绝不会续到新包后面拼出一个 SHA 永远对不上的文件。
type pckMeta struct {
	ETag     string `json:"etag"`
	Size     int64  `json:"size"`
	SHA256   string `json:"sha256"`
	Segments int    `json:"segments"`
	Done     []int  `json:"done"`
}

var errRangeUnsupported = errors.New("服务器不支持 Range 分段下载")

func loadMeta(path string) (*pckMeta, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var m pckMeta
	if err := json.Unmarshal(b, &m); err != nil {
		return nil, err
	}
	return &m, nil
}

func saveMeta(path string, m *pckMeta) error {
	b, err := json.Marshal(m)
	if err != nil {
		return err
	}
	tmp := path + tmpSuffix
	if err := os.WriteFile(tmp, b, 0o666); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func doneList(done []bool) []int {
	var out []int
	for i, d := range done {
		if d {
			out = append(out, i)
		}
	}
	return out
}

func anyDone(done []bool) bool {
	for _, d := range done {
		if d {
			return true
		}
	}
	return false
}

// segmentRange 返回第 idx 段的字节范围 [start, end)。
func segmentRange(idx int, segSize int64) (start, end int64) {
	start = int64(idx) * segSize
	end = start + segSize
	if end > pckSize {
		end = pckSize
	}
	return start, end
}

// headPCK 问服务器要当前资源包的 ETag、大小和是否支持 Range。
func headPCK(url string) (etag string, size int64, acceptRanges bool, err error) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodHead, url, nil)
	if err != nil {
		return "", 0, false, err
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return "", 0, false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", 0, false, fmt.Errorf("HEAD %s", resp.Status)
	}
	etag = strings.Trim(resp.Header.Get("ETag"), "\"")
	size = resp.ContentLength
	acceptRanges = strings.Contains(resp.Header.Get("Accept-Ranges"), "bytes")
	return etag, size, acceptRanges, nil
}

// downloadPCK 从 R2 单源下载：多线程分段下载 + sidecar 校验断点，
// 失败自动重试（最多 downloadMaxAttempts 次，每次重试都接着没完成的分段继续）。
func downloadPCK(dest string) error {
	fmt.Printf("正在从 %s 下载资源包…\n", sourceHost(pckURL))
	var lastErr error
	for i := 0; i < downloadMaxAttempts; i++ {
		if i > 0 {
			fmt.Printf("第 %d 次重试…\n", i+1)
		}
		if err := downloadOnce(pckURL, dest); err == nil {
			return nil
		} else {
			lastErr = err
			fmt.Printf("下载失败：%v\n", err)
		}
	}
	return fmt.Errorf("下载失败（已重试 %d 次），最后一次错误：%w", downloadMaxAttempts, lastErr)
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

// downloadOnce 下载一次：先 HEAD 校验断点，再多线程分段下载；
// 返回 nil 表示 tmp 已下完且大小对，调用方随后把它改名成正式 .pck。
func downloadOnce(url, dest string) error {
	tmp := dest + tmpSuffix
	metaPath := dest + metaSuffix
	startTime := time.Now()
	ctx, cancel := context.WithTimeout(context.Background(), downloadAttemptTimeout)
	defer cancel()

	segSize := int64((pckSize + downloadSegments - 1) / downloadSegments)
	etag, size, acceptRanges, herr := headPCK(url)

	// 1. 校验断点：sidecar 必须存在且与服务器一致，否则删掉旧断点从头下。
	resuming := false
	done := make([]bool, downloadSegments)
	apply := func(meta *pckMeta, tmpSize int64) {
		for _, i := range meta.Done {
			if i >= 0 && i < downloadSegments {
				if _, e := segmentRange(i, segSize); e <= tmpSize {
					done[i] = true
				}
			}
		}
	}
	discard := func(msg string) {
		if _, err := os.Stat(tmp); err == nil {
			fmt.Println(msg)
		}
		os.Remove(tmp)
		os.Remove(metaPath)
	}
	if herr == nil {
		if size > 0 && size != pckSize {
			return fmt.Errorf("服务器上的资源包大小为 %d 字节，与安装器期望的 %d 字节不一致（资源包可能已更新，请下载新版安装器）", size, pckSize)
		}
		meta, mErr := loadMeta(metaPath)
		tmpFi, statErr := os.Stat(tmp)
		if mErr != nil || meta.ETag != etag || meta.Size != pckSize || meta.SHA256 != pckSHA256 || meta.Segments != downloadSegments || statErr != nil || tmpFi.Size() > pckSize {
			discard("断点文件与服务器不一致，已删除，从头下载。")
		} else {
			apply(meta, tmpFi.Size())
			if anyDone(done) {
				resuming = true
			}
		}
	} else {
		fmt.Printf("无法连接服务器校验断点（%v），按本地记录续传…\n", herr)
		meta, mErr := loadMeta(metaPath)
		tmpFi, statErr := os.Stat(tmp)
		if mErr != nil || meta.Size != pckSize || meta.SHA256 != pckSHA256 || meta.Segments != downloadSegments || statErr != nil || tmpFi.Size() > pckSize {
			discard("断点文件无法验证，已删除，从头下载。")
		} else {
			apply(meta, tmpFi.Size())
			if anyDone(done) {
				resuming = true
				etag = meta.ETag
			}
		}
	}

	if resuming {
		var have int64
		for i, d := range done {
			if d {
				s, e := segmentRange(i, segSize)
				have += e - s
			}
		}
		fmt.Printf("断点续传：已下载 %.1f MB，继续下载…\n", float64(have)/1048576)
	} else {
		// 从头下：先把 sidecar 写好，之后每完成一段就更新它。
		if err := saveMeta(metaPath, &pckMeta{ETag: etag, Size: pckSize, SHA256: pckSHA256, Segments: downloadSegments, Done: []int{}}); err != nil {
			return err
		}
	}

	// 2. 下载。
	if herr == nil && !acceptRanges {
		// 服务器不支持 Range：单线程从头下。
		os.Remove(tmp)
		os.Remove(metaPath)
		if err := downloadSingle(ctx, url, tmp, ""); err != nil {
			return err
		}
	} else if err := downloadMulti(ctx, url, tmp, metaPath, etag, done); err != nil {
		if errors.Is(err, errRangeUnsupported) {
			fmt.Println("该源不支持断点续传，从头下载…")
			os.Remove(tmp)
			os.Remove(metaPath)
			if err := downloadSingle(ctx, url, tmp, ""); err != nil {
				return err
			}
		} else {
			return err
		}
	}

	// 3. 验大小，改名。
	fi, err := os.Stat(tmp)
	if err != nil {
		return err
	}
	if fi.Size() != pckSize {
		return fmt.Errorf("下载不完整：文件 %d 字节，期望 %d 字节（断点已保留，重跑可续传）", fi.Size(), pckSize)
	}
	elapsed := time.Since(startTime)
	fmt.Printf("下载完成，用时 %s，平均 %.1f MB/s。\n", elapsed.Round(time.Second), float64(pckSize)/1048576/elapsed.Seconds())
	if err := os.Rename(tmp, dest); err != nil {
		return err
	}
	os.Remove(metaPath)
	return nil
}

// downloadMulti 用 downloadSegments 个并行 Range 请求下载 tmp，
// done 里为 true 的分段跳过（断点续传）；每完成一段就更新 sidecar。
func downloadMulti(ctx context.Context, url, tmp, metaPath, etag string, done []bool) error {
	segSize := int64((pckSize + downloadSegments - 1) / downloadSegments)
	f, err := os.OpenFile(tmp, os.O_WRONLY|os.O_CREATE, 0o666)
	if err != nil {
		return err
	}
	defer f.Close()

	var base int64
	for i, d := range done {
		if d {
			s, e := segmentRange(i, segSize)
			base += e - s
		}
	}
	var written int64
	progDone := make(chan struct{})
	go func() {
		t := time.NewTicker(2 * time.Second)
		defer t.Stop()
		start := time.Now()
		for {
			select {
			case <-progDone:
				return
			case <-t.C:
				total := base + atomic.LoadInt64(&written)
				fmt.Printf("\r下载进度：%d%%（%.1f MB / %.1f MB，用时 %s）",
					total*100/pckSize, float64(total)/1048576, float64(pckSize)/1048576,
					time.Since(start).Round(time.Second))
			}
		}
	}()

	multiCtx, multiCancel := context.WithCancel(ctx)
	defer multiCancel()
	var wg sync.WaitGroup
	errCh := make(chan error, downloadSegments)
	var metaMu sync.Mutex
	for i := 0; i < downloadSegments; i++ {
		if done[i] {
			continue
		}
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			if err := downloadSegment(multiCtx, url, etag, f, idx, segSize, &written); err != nil {
				multiCancel()
				errCh <- err
				return
			}
			metaMu.Lock()
			done[idx] = true
			_ = saveMeta(metaPath, &pckMeta{ETag: etag, Size: pckSize, SHA256: pckSHA256, Segments: downloadSegments, Done: doneList(done)})
			metaMu.Unlock()
		}(i)
	}
	wg.Wait()
	close(progDone)
	fmt.Println()
	close(errCh)
	var firstErr error
	rangeUnsupported := false
	for err := range errCh {
		if errors.Is(err, errRangeUnsupported) {
			rangeUnsupported = true
		} else if firstErr == nil {
			firstErr = err
		}
	}
	if rangeUnsupported {
		return errRangeUnsupported
	}
	if firstErr != nil {
		return firstErr
	}
	if fi, err := f.Stat(); err != nil {
		return err
	} else if fi.Size() != pckSize {
		return fmt.Errorf("下载不完整：文件 %d 字节，期望 %d 字节（断点已保留，重跑可续传）", fi.Size(), pckSize)
	}
	return nil
}

// downloadSegment 下完一个分段（失败只重下这个段，最多 downloadMaxAttempts 次）。
func downloadSegment(ctx context.Context, url, etag string, f *os.File, idx int, segSize int64, written *int64) error {
	start, end := segmentRange(idx, segSize)
	var lastErr error
	for attempt := 0; attempt < downloadMaxAttempts; attempt++ {
		if err := ctx.Err(); err != nil {
			return err
		}
		if attempt > 0 {
			fmt.Printf("分段 %d 第 %d 次重试…\n", idx, attempt+1)
			time.Sleep(time.Second)
		}
		if err := downloadSegmentOnce(ctx, url, etag, f, start, end, written); err == nil {
			return nil
		} else {
			lastErr = err
		}
	}
	return fmt.Errorf("分段 %d 下载失败（已重试 %d 次）：%w", idx, downloadMaxAttempts, lastErr)
}

func downloadSegmentOnce(ctx context.Context, url, etag string, f *os.File, start, end int64, written *int64) error {
	segCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	req, err := http.NewRequestWithContext(segCtx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end-1))
	if etag != "" {
		req.Header.Set("If-Range", etag)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusOK {
		// 服务器忽略了 Range（或 If-Range 没对上），返回了全文。
		return errRangeUnsupported
	}
	if resp.StatusCode != http.StatusPartialContent {
		return fmt.Errorf("分段 HTTP %s", resp.Status)
	}
	if resp.ContentLength >= 0 && resp.ContentLength != end-start {
		return fmt.Errorf("分段长度不符：收到 %d 字节，期望 %d 字节", resp.ContentLength, end-start)
	}
	body := newStallReader(resp.Body, cancel)
	defer body.Close()
	off := start
	buf := make([]byte, 1<<20)
	for {
		n, rerr := body.Read(buf)
		if n > 0 {
			if _, werr := f.WriteAt(buf[:n], off); werr != nil {
				return werr
			}
			off += int64(n)
			atomic.AddInt64(written, int64(n))
		}
		if rerr != nil {
			if rerr == io.EOF {
				break
			}
			return rerr
		}
	}
	if off != end {
		return fmt.Errorf("分段不完整：收到 %d 字节，期望 %d 字节", off-start, end-start)
	}
	return nil
}

// downloadSingle 单线程下载（服务器不支持 Range 时的回退）：
// 按 tmp 已有大小续传，带 If-Range 校验；下完验大小。
func downloadSingle(ctx context.Context, url, tmp, etag string) error {
	var start int64
	if fi, err := os.Stat(tmp); err == nil {
		start = fi.Size()
		if start >= pckSize {
			os.Remove(tmp)
			start = 0
		}
	}
	reqCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "CampusVPPDemo-Installer/1.0")
	if start > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", start))
		if etag != "" {
			req.Header.Set("If-Range", etag)
		}
		fmt.Printf("断点续传：已下载 %.1f MB，继续下载…\n", float64(start)/1048576)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if start > 0 && resp.StatusCode == http.StatusOK {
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
	return nil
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
