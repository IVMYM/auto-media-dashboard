package collectors

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	"auto-media-dashboard/internal/state"
)

type RcloneCollector struct {
	rcURL         string
	logPaths      []string
	adultLogPaths []string
	client        *http.Client
}

func NewRcloneCollector() *RcloneCollector {
	rcURL := strings.TrimRight(os.Getenv("RCLONE_RC_URL"), "/")
	if rcURL == "" {
		rcURL = "http://host.docker.internal:5572"
	}
	rawLogs := os.Getenv("RCLONE_UPLOAD_LOGS")
	if rawLogs == "" {
		rawLogs = "/logs/qb-upload.log,/logs/aria2-upload.log"
	}
	var paths []string
	for _, p := range strings.Split(rawLogs, ",") {
		p = strings.TrimSpace(p)
		if p != "" {
			paths = append(paths, p)
		}
	}
	rawAdultLogs := os.Getenv("RCLONE_ADULT_UPLOAD_LOGS")
	if rawAdultLogs == "" {
		rawAdultLogs = "/logs/qb-upload-adult.log,/logs/aria2-upload-adult.log"
	}
	var adultPaths []string
	for _, p := range strings.Split(rawAdultLogs, ",") {
		p = strings.TrimSpace(p)
		if p != "" {
			adultPaths = append(adultPaths, p)
		}
	}
	return &RcloneCollector{
		rcURL:         rcURL,
		logPaths:      paths,
		adultLogPaths: adultPaths,
		client:        &http.Client{Timeout: 2 * time.Second},
	}
}

func (r *RcloneCollector) Collect(ctx context.Context) state.GDriveUploadState {
	normal, _ := r.CollectWithAdult(ctx)
	return normal
}

func (r *RcloneCollector) CollectWithAdult(ctx context.Context) (state.GDriveUploadState, state.GDriveUploadState) {
	out := state.GDriveUploadState{
		Items: []state.GDriveUploadItem{},
	}
	adultOut := state.GDriveUploadState{
		Items: []state.GDriveUploadItem{},
	}

	// 1. Query rclone mount RC API (/core/stats + /vfs/stats)
	type rcTransfer struct {
		Name       string  `json:"name"`
		Bytes      int64   `json:"bytes"`
		Size       int64   `json:"size"`
		Percentage float64 `json:"percentage"`
		Speed      float64 `json:"speed"`
		SpeedAvg   float64 `json:"speedAvg"`
		ETA        *int64  `json:"eta"`
	}
	type rcCoreStats struct {
		Speed        float64      `json:"speed"`
		Transferring []rcTransfer `json:"transferring"`
	}
	var core rcCoreStats
	if r.postRC(ctx, "/core/stats", &core) {
		for _, tr := range core.Transferring {
			spd := int64(tr.Speed)
			if spd <= 0 {
				spd = int64(tr.SpeedAvg)
			}
			eta := int64(0)
			if tr.ETA != nil && *tr.ETA > 0 {
				eta = *tr.ETA
			}
			item := state.GDriveUploadItem{
				Name:     tr.Name,
				Source:   "rclone-mount",
				Bytes:    tr.Bytes,
				Size:     tr.Size,
				Progress: tr.Percentage,
				Speed:    spd,
				ETA:      eta,
			}
			lowName := strings.ToLower(tr.Name)
			if strings.Contains(lowName, "private/jav") || strings.HasPrefix(lowName, "adult/") {
				adultOut.Items = append(adultOut.Items, item)
				adultOut.TotalSpeed += spd
			} else {
				out.Items = append(out.Items, item)
				out.TotalSpeed += spd
			}
		}
	}

	type rcVfsDiskCache struct {
		BytesUsed         int64 `json:"bytesUsed"`
		UploadsInProgress int   `json:"uploadsInProgress"`
		UploadsQueued     int   `json:"uploadsQueued"`
	}
	type rcVfsStats struct {
		DiskCache rcVfsDiskCache `json:"diskCache"`
	}
	var vfs rcVfsStats
	if r.postRC(ctx, "/vfs/stats", &vfs) {
		out.CacheBytes = vfs.DiskCache.BytesUsed
		out.QueuedCount = vfs.DiskCache.UploadsQueued
		if vfs.DiskCache.UploadsInProgress > len(out.Items) {
			out.ActiveCount = vfs.DiskCache.UploadsInProgress
		}
	}

	// 2. Parse active rclone move upload logs (if modified in last 75s)
	for _, lp := range r.logPaths {
		for _, item := range parseRecentRcloneLog(lp) {
			out.Items = append(out.Items, item)
			out.TotalSpeed += item.Speed
		}
	}
	for _, lp := range r.adultLogPaths {
		for _, item := range parseRecentRcloneLog(lp) {
			adultOut.Items = append(adultOut.Items, item)
			adultOut.TotalSpeed += item.Speed
		}
	}

	if len(out.Items) > out.ActiveCount {
		out.ActiveCount = len(out.Items)
	}
	adultOut.ActiveCount = len(adultOut.Items)
	return out, adultOut
}

func (r *RcloneCollector) postRC(ctx context.Context, path string, dst interface{}) bool {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, r.rcURL+path, bytes.NewReader([]byte("{}")))
	if err != nil {
		return false
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := r.client.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return false
	}
	return json.NewDecoder(resp.Body).Decode(dst) == nil
}

// Matches rclone INFO log line:
//  *  4k688.com@SODS-109-LTX.mp4: 44% / 10.589 GiB, 13.652 MiB/s, 7m19s
var reTransferLine = regexp.MustCompile(`^\s*\*\s+(.+?):\s+(\d+(?:\.\d+)?)%\s*/\s*([\d.]+)\s*([KMGT]?i?B),\s*([\d.]+)\s*([KMGT]?i?B)/s(?:,\s*([^\s,]+))?`)

func parseRecentRcloneLog(path string) []state.GDriveUploadItem {
	fi, err := os.Stat(path)
	if err != nil || time.Since(fi.ModTime()) > 75*time.Second {
		return nil
	}
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()

	// Read last 4KB of log
	const tailSize = 4096
	start := fi.Size() - tailSize
	if start < 0 {
		start = 0
	}
	buf := make([]byte, fi.Size()-start)
	if _, err := f.ReadAt(buf, start); err != nil {
		return nil
	}
	lines := strings.Split(string(buf), "\n")
	// Check if the very last non-empty line is "Upload finished successfully"
	for i := len(lines) - 1; i >= 0; i-- {
		l := strings.TrimSpace(lines[i])
		if l == "" {
			continue
		}
		if strings.Contains(l, "Upload finished successfully:") {
			return nil
		}
		break
	}

	// Find the last "Transferring:" block
	lastIdx := -1
	for i := len(lines) - 1; i >= 0; i-- {
		if strings.TrimSpace(lines[i]) == "Transferring:" {
			lastIdx = i
			break
		}
	}
	if lastIdx < 0 {
		return nil
	}

	var items []state.GDriveUploadItem
	for i := lastIdx + 1; i < len(lines); i++ {
		line := lines[i]
		if strings.TrimSpace(line) == "" {
			break
		}
		m := reTransferLine.FindStringSubmatch(line)
		if m == nil {
			continue
		}
		pct, _ := strconv.ParseFloat(m[2], 64)
		sz := parseSizeBytes(m[3], m[4])
		spd := parseSizeBytes(m[5], m[6])
		eta := parseETASec(m[7])
		items = append(items, state.GDriveUploadItem{
			Name:     strings.TrimSpace(m[1]),
			Source:   "rclone-move",
			Bytes:    int64(float64(sz) * pct / 100.0),
			Size:     sz,
			Progress: pct,
			Speed:    spd,
			ETA:      eta,
		})
	}
	return items
}

func parseSizeBytes(valStr, unit string) int64 {
	v, _ := strconv.ParseFloat(valStr, 64)
	switch strings.ToUpper(unit) {
	case "KIB", "KB":
		return int64(v * 1024)
	case "MIB", "MB":
		return int64(v * 1024 * 1024)
	case "GIB", "GB":
		return int64(v * 1024 * 1024 * 1024)
	case "TIB", "TB":
		return int64(v * 1024 * 1024 * 1024 * 1024)
	default:
		return int64(v)
	}
}

func parseETASec(s string) int64 {
	s = strings.TrimSpace(s)
	if s == "" || s == "-" {
		return 0
	}
	d, err := time.ParseDuration(s)
	if err != nil {
		return 0
	}
	return int64(d.Seconds())
}
