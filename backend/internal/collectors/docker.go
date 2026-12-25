package collectors

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"strings"
	"time"

	"auto-media-dashboard/internal/state"
)

type DockerCollector struct {
	sockPath string
	client   *http.Client
	targets  []string
}

func NewDockerCollector(sockPath string, targets []string) *DockerCollector {
	transport := &http.Transport{
		MaxIdleConns:        10,
		MaxIdleConnsPerHost: 10,
		IdleConnTimeout:     60 * time.Second,
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return (&net.Dialer{Timeout: 2 * time.Second}).DialContext(ctx, "unix", sockPath)
		},
	}
	return &DockerCollector{
		sockPath: sockPath,
		targets:  targets,
		client: &http.Client{
			Transport: transport,
			Timeout:   4 * time.Second,
		},
	}
}

type dockerPSItem struct {
	ID     string   `json:"Id"`
	Names  []string `json:"Names"`
	Image  string   `json:"Image"`
	State  string   `json:"State"`
	Status string   `json:"Status"`
}

func (d *DockerCollector) Collect(ctx context.Context) []state.ContainerInfo {
	result := make([]state.ContainerInfo, 0, len(d.targets))
	if _, err := os.Stat(d.sockPath); err != nil {
		for _, name := range d.targets {
			result = append(result, state.ContainerInfo{
				Name:   name,
				State:  "unavailable",
				Status: "docker.sock 未挂载",
			})
		}
		return result
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://docker/containers/json?all=1", nil)
	if err != nil {
		return result
	}
	resp, err := d.client.Do(req)
	if err != nil {
		for _, name := range d.targets {
			result = append(result, state.ContainerInfo{
				Name:   name,
				State:  "error",
				Status: err.Error(),
			})
		}
		return result
	}
	defer resp.Body.Close()

	var items []dockerPSItem
	if err := json.NewDecoder(resp.Body).Decode(&items); err != nil {
		return result
	}

	byName := make(map[string]dockerPSItem, len(items))
	for _, it := range items {
		for _, rawName := range it.Names {
			clean := strings.TrimPrefix(rawName, "/")
			byName[clean] = it
		}
	}

	for _, target := range d.targets {
		if it, ok := byName[target]; ok {
			shortID := it.ID
			if len(shortID) > 12 {
				shortID = shortID[:12]
			}
			result = append(result, state.ContainerInfo{
				Name:    target,
				ID:      shortID,
				State:   strings.ToLower(it.State),
				Status:  it.Status,
				Image:   it.Image,
				Running: strings.EqualFold(it.State, "running"),
			})
		} else {
			result = append(result, state.ContainerInfo{
				Name:    target,
				State:   "missing",
				Status:  "未找到容器",
				Running: false,
			})
		}
	}

	return result
}

func (d *DockerCollector) IsAllowedTarget(name string) bool {
	for _, t := range d.targets {
		if t == name {
			return true
		}
	}
	return false
}

func (d *DockerCollector) RestartContainer(ctx context.Context, name string) error {
	if !d.IsAllowedTarget(name) {
		return fmt.Errorf("容器 %s 不在受控列表 MONITOR_CONTAINERS 中", name)
	}
	url := fmt.Sprintf("http://docker/containers/%s/restart?t=5", name)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, nil)
	if err != nil {
		return err
	}
	client := &http.Client{
		Transport: d.client.Transport,
		Timeout:   15 * time.Second,
	}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return fmt.Errorf("Docker 返回 %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
	}
	return nil
}

func (d *DockerCollector) GetContainerLogs(ctx context.Context, name string, tail int) (string, error) {
	if !d.IsAllowedTarget(name) {
		return "", fmt.Errorf("容器 %s 不在受控列表 MONITOR_CONTAINERS 中", name)
	}
	if tail <= 0 || tail > 500 {
		tail = 150
	}
	url := fmt.Sprintf("http://docker/containers/%s/logs?stdout=1&stderr=1&timestamps=1&tail=%d", name, tail)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return "", err
	}
	resp, err := d.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return "", fmt.Errorf("Docker 返回 %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
	if err != nil {
		return "", err
	}
	return demuxDockerLogs(raw), nil
}

// demuxDockerLogs strips Docker's 8-byte multiplexed header when present.
func demuxDockerLogs(raw []byte) string {
	if len(raw) < 8 {
		return string(raw)
	}
	var out bytes.Buffer
	pos := 0
	for pos+8 <= len(raw) {
		streamType := raw[pos]
		if (streamType != 1 && streamType != 2 && streamType != 0) ||
			raw[pos+1] != 0 || raw[pos+2] != 0 || raw[pos+3] != 0 {
			// Probably TTY plain stream
			if pos == 0 {
				return string(raw)
			}
			break
		}
		frameLen := int(binary.BigEndian.Uint32(raw[pos+4 : pos+8]))
		pos += 8
		if frameLen < 0 || pos+frameLen > len(raw) {
			if pos == 8 {
				return string(raw)
			}
			out.Write(raw[pos:])
			break
		}
		out.Write(raw[pos : pos+frameLen])
		pos += frameLen
	}
	if out.Len() == 0 {
		return string(raw)
	}
	return out.String()
}
