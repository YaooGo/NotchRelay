package adapter

import (
	"bufio"
	"bytes"
	"io"
	"os"
	"strings"
	"time"
)

// ForEachJSONLLine streams a JSONL file line by line without bufio.Scanner's token size limit.
// Real agent logs often contain multi-megabyte lines (tool outputs, prompt shapes, base64 blobs).
func ForEachJSONLLine(path string, fn func(line []byte) error) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()

	reader := bufio.NewReaderSize(f, 64*1024)
	for {
		line, err := reader.ReadBytes('\n')
		if len(line) > 0 {
			trimmed := bytes.TrimSpace(line)
			if len(trimmed) > 0 {
				if cbErr := fn(trimmed); cbErr != nil {
					return cbErr
				}
			}
		}
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

// ParseTimestamp parses RFC3339Nano / RFC3339 timestamps commonly found in agent logs.
func ParseTimestamp(raw string) time.Time {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return time.Time{}
	}
	if t, err := time.Parse(time.RFC3339Nano, raw); err == nil {
		return t
	}
	if t, err := time.Parse(time.RFC3339, raw); err == nil {
		return t
	}
	return time.Time{}
}

// CleanTitle converts a raw user prompt into a concise single-line title.
func CleanTitle(s string, maxRunes int) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return "(untitled session)"
	}
	// Replace newlines and collapse consecutive whitespace.
	fields := strings.Fields(s)
	joined := strings.Join(fields, " ")
	runes := []rune(joined)
	if maxRunes > 0 && len(runes) > maxRunes {
		return string(runes[:maxRunes-1]) + "…"
	}
	return joined
}

// AppendUnique appends val to slice if non-empty and not already present.
func AppendUnique(slice []string, val string) []string {
	val = strings.TrimSpace(val)
	if val == "" {
		return slice
	}
	for _, existing := range slice {
		if existing == val {
			return slice
		}
	}
	return append(slice, val)
}
