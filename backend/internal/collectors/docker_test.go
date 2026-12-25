package collectors

import (
	"bytes"
	"encoding/binary"
	"testing"
)

func TestDemuxDockerLogs(t *testing.T) {
	var buf bytes.Buffer
	writeFrame := func(stream byte, msg string) {
		var hdr [8]byte
		hdr[0] = stream
		binary.BigEndian.PutUint32(hdr[4:8], uint32(len(msg)))
		buf.Write(hdr[:])
		buf.WriteString(msg)
	}

	writeFrame(1, "hello stdout\n")
	writeFrame(2, "warn stderr\n")

	got := demuxDockerLogs(buf.Bytes())
	want := "hello stdout\nwarn stderr\n"
	if got != want {
		t.Fatalf("demux mismatch: got %q, want %q", got, want)
	}

	// Plain TTY fallback
	plain := "plain tty log line\n"
	if gotPlain := demuxDockerLogs([]byte(plain)); gotPlain != plain {
		t.Fatalf("plain fallback mismatch: got %q, want %q", gotPlain, plain)
	}
}
