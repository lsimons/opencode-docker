package main

import (
	"bytes"
	"strings"
	"testing"
)

// Placeholder tests from project setup. Replace with real tests as the
// CLI grows.
func TestRunVersion(t *testing.T) {
	t.Parallel()

	var stdout, stderr bytes.Buffer
	if code := run([]string{"version"}, &stdout, &stderr); code != 0 {
		t.Fatalf("run(version) = %d, want 0; stderr: %s", code, stderr.String())
	}
	if !strings.HasPrefix(stdout.String(), "ocd ") {
		t.Errorf("stdout = %q, want prefix %q", stdout.String(), "ocd ")
	}
}

func TestRunUnknown(t *testing.T) {
	t.Parallel()

	var stdout, stderr bytes.Buffer
	if code := run(nil, &stdout, &stderr); code != 2 {
		t.Fatalf("run() = %d, want 2", code)
	}
	if !strings.Contains(stderr.String(), "usage") {
		t.Errorf("stderr = %q, want usage line", stderr.String())
	}
}
