package magnet

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"
)

var (
	reJavtxtWork = regexp.MustCompile(`(?is)<a class="work"[^>]*>.*?<h4 class="work-id">\s*([^<]+?)\s*</h4>\s*<h4 class="work-title">\s*([^<]+?)\s*</h4>`)
	reJpPromo    = regexp.MustCompile(`（ブルーレイディスク）|【FANZA限定】|生写真\d*枚セット|パンティと生写真付き|チェキ付き`)
)

// ContainsJapaneseKana returns true if s contains Hiragana or Katakana characters.
func ContainsJapaneseKana(s string) bool {
	for _, r := range s {
		if (r >= 0x3040 && r <= 0x309F) || (r >= 0x30A0 && r <= 0x30FF) || (r >= 0xFF66 && r <= 0xFF9D) {
			return true
		}
	}
	return false
}

func cleanJpTitle(s string) string {
	s = reJpPromo.ReplaceAllString(s, "")
	return strings.TrimSpace(strings.Join(strings.Fields(s), " "))
}

func (e *Engine) lookupCachedZh(key string) (string, bool) {
	e.mu.RLock()
	defer e.mu.RUnlock()
	if e.st.ZhTitles == nil {
		return "", false
	}
	v, ok := e.st.ZhTitles[key]
	return v, ok && v != ""
}

func (e *Engine) saveCachedZhBatch(pairs map[string]string) {
	if len(pairs) == 0 {
		return
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.st.ZhTitles == nil {
		e.st.ZhTitles = make(map[string]string)
	}
	// Cap cache size to keep state file lightweight
	if len(e.st.ZhTitles) > 4500 {
		e.st.ZhTitles = make(map[string]string)
	}
	for k, v := range pairs {
		v = strings.TrimSpace(v)
		if k != "" && v != "" {
			e.st.ZhTitles[k] = v
		}
	}
}

// fetchJavtxtZhTitle queries javtxt.com for an idiomatic human/curated Chinese title by JAV code.
func (e *Engine) fetchJavtxtZhTitle(ctx context.Context, code string) string {
	norm := normalizeJavCode(code)
	if norm == "" {
		return ""
	}
	tCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()

	u := "https://javtxt.com/search?type=id&q=" + url.QueryEscape(norm)
	htmlTxt, err := e.fetchText(tCtx, u, map[string]string{
		"Referer": "https://javtxt.com/",
	})
	if err != nil {
		return ""
	}
	for _, m := range reJavtxtWork.FindAllStringSubmatch(htmlTxt, 5) {
		if len(m) < 3 {
			continue
		}
		gotCode := normalizeJavCode(stripHTML(m[1]))
		gotTitle := stripHTML(m[2])
		if gotCode == norm && gotTitle != "" && !ContainsJapaneseKana(gotTitle) {
			return gotTitle
		}
	}
	return ""
}

// batchGoogleTranslateJaToZh translates a slice of Japanese strings into Simplified Chinese in chunks.
func (e *Engine) batchGoogleTranslateJaToZh(ctx context.Context, texts []string) []string {
	out := make([]string, len(texts))
	if len(texts) == 0 {
		return out
	}

	const chunkSize = 20
	for start := 0; start < len(texts); start += chunkSize {
		end := start + chunkSize
		if end > len(texts) {
			end = len(texts)
		}
		chunk := texts[start:end]
		cleaned := make([]string, len(chunk))
		for i, t := range chunk {
			c := cleanJpTitle(t)
			// Replace newlines so line splitting stays 1:1
			c = strings.ReplaceAll(c, "\n", " ")
			if c == "" {
				c = "-"
			}
			cleaned[i] = c
		}

		joined := strings.Join(cleaned, "\n")
		tCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
		u := "https://translate.googleapis.com/translate_a/single?client=gtx&sl=ja&tl=zh-CN&dt=t&q=" + url.QueryEscape(joined)
		raw, err := e.fetchText(tCtx, u, nil)
		cancel()
		if err != nil {
			continue
		}

		// Response format: [ [ ["translated segment", "orig segment", ...], ... ], ... ]
		var root []json.RawMessage
		if json.Unmarshal([]byte(raw), &root) != nil || len(root) == 0 {
			continue
		}
		var segs [][]json.RawMessage
		if json.Unmarshal(root[0], &segs) != nil {
			continue
		}
		var sb strings.Builder
		for _, seg := range segs {
			if len(seg) > 0 {
				var piece string
				if json.Unmarshal(seg[0], &piece) == nil {
					sb.WriteString(piece)
				}
			}
		}
		lines := strings.Split(sb.String(), "\n")
		if len(lines) == len(chunk) {
			for i, l := range lines {
				l = strings.TrimSpace(l)
				if l != "" && l != "-" {
					out[start+i] = l
				}
			}
		}
	}
	return out
}

// TranslateFeedItems enriches adult FeedItems in-place with Chinese titles (using cache -> javtxt.com -> Google GTX fallback).
func (e *Engine) TranslateFeedItems(ctx context.Context, items []FeedItem) {
	if len(items) == 0 {
		return
	}

	newCache := make(map[string]string)
	var newCacheMu sync.Mutex

	// Step 1: Check persistent cache & collect codes needing javtxt lookup
	var needJavtxtIdx []int
	for i := range items {
		it := &items[i]
		if it.Title == "" || !ContainsJapaneseKana(it.Title) {
			continue
		}
		codeKey := ""
		if c := normalizeJavCode(it.Code); c != "" {
			codeKey = "code:" + c
			if zh, ok := e.lookupCachedZh(codeKey); ok && !ContainsJapaneseKana(zh) {
				it.OrigTitle = it.Title
				it.Title = zh
				continue
			}
		}
		txtKey := "txt:" + cleanJpTitle(it.Title)
		if zh, ok := e.lookupCachedZh(txtKey); ok && !ContainsJapaneseKana(zh) {
			it.OrigTitle = it.Title
			it.Title = zh
			continue
		}
		if codeKey != "" && it.Category != "sukebei_latest" {
			needJavtxtIdx = append(needJavtxtIdx, i)
		}
	}

	// Step 2: Bounded concurrent javtxt.com lookup for curated Chinese titles
	if len(needJavtxtIdx) > 0 {
		sem := make(chan struct{}, 6)
		var wg sync.WaitGroup
		for _, idx := range needJavtxtIdx {
			wg.Add(1)
			go func(i int) {
				defer wg.Done()
				select {
				case sem <- struct{}{}:
				case <-ctx.Done():
					return
				}
				defer func() { <-sem }()

				code := normalizeJavCode(items[i].Code)
				zh := e.fetchJavtxtZhTitle(ctx, code)
				if zh != "" {
					newCacheMu.Lock()
					items[i].OrigTitle = items[i].Title
					items[i].Title = zh
					newCache["code:"+code] = zh
					newCacheMu.Unlock()
				}
			}(idx)
		}
		wg.Wait()
	}

	// Step 3: Batch Google Translate fallback for any remaining items still containing Japanese kana
	var remainIdx []int
	var remainTexts []string
	for i := range items {
		if ContainsJapaneseKana(items[i].Title) {
			remainIdx = append(remainIdx, i)
			remainTexts = append(remainTexts, items[i].Title)
		}
	}
	if len(remainTexts) > 0 {
		translated := e.batchGoogleTranslateJaToZh(ctx, remainTexts)
		for k, idx := range remainIdx {
			zh := strings.TrimSpace(translated[k])
			if zh != "" {
				orig := items[idx].Title
				items[idx].OrigTitle = orig
				// Prefix code for Sukebei raw titles if code isn't already obvious
				if items[idx].Category == "sukebei_latest" && items[idx].Code != "" && !strings.Contains(strings.ToUpper(zh), strings.ToUpper(items[idx].Code)) {
					zh = fmt.Sprintf("[%s] %s", items[idx].Code, zh)
				}
				items[idx].Title = zh
				if c := normalizeJavCode(items[idx].Code); c != "" && items[idx].Category != "sukebei_latest" {
					newCache["code:"+c] = zh
				} else {
					newCache["txt:"+cleanJpTitle(orig)] = zh
				}
			}
		}
	}

	e.saveCachedZhBatch(newCache)
}

// TranslateMagnetResults populates TitleZh on Japanese magnet results in adult mode.
func (e *Engine) TranslateMagnetResults(ctx context.Context, results []MagnetResult) {
	if len(results) == 0 {
		return
	}
	newCache := make(map[string]string)
	var remainIdx []int
	var remainTexts []string

	for i := range results {
		name := results[i].Name
		if !ContainsJapaneseKana(name) {
			continue
		}
		key := "mag:" + cleanJpTitle(name)
		if zh, ok := e.lookupCachedZh(key); ok {
			results[i].TitleZh = zh
			continue
		}
		if len(remainTexts) < 25 {
			remainIdx = append(remainIdx, i)
			remainTexts = append(remainTexts, name)
		}
	}

	if len(remainTexts) > 0 {
		translated := e.batchGoogleTranslateJaToZh(ctx, remainTexts)
		for k, idx := range remainIdx {
			zh := strings.TrimSpace(translated[k])
			if zh != "" {
				results[idx].TitleZh = zh
				newCache["mag:"+cleanJpTitle(results[idx].Name)] = zh
			}
		}
		e.saveCachedZhBatch(newCache)
	}
}
