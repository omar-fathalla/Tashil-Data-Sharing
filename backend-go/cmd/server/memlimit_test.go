package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestGoMemoryLimitScaling(t *testing.T) {
	if got := goMemoryLimit(0); got != 1536<<20 {
		t.Fatalf("unknown container limit: got %d, want %d", got, int64(1536<<20))
	}
	if got := goMemoryLimit(4 << 30); got != 3<<30 {
		t.Fatalf("4Gi container: got %d, want %d", got, int64(3<<30))
	}
	if got := goMemoryLimit(2 << 30); got != 1536<<20 {
		t.Fatalf("2Gi container: got %d, want %d", got, int64(1536<<20))
	}
}

func TestReadCgroupMemoryMaxFrom(t *testing.T) {
	dir := t.TempDir()
	v2 := filepath.Join(dir, "memory.max")
	v1 := filepath.Join(dir, "memory.limit_in_bytes")
	if err := os.WriteFile(v2, []byte("max\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(v1, []byte("4294967296\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := readCgroupMemoryMaxFrom(v2, v1); got != 4<<30 {
		t.Fatalf("fallback to v1: got %d, want %d", got, int64(4<<30))
	}
	if err := os.WriteFile(v2, []byte("4294967296\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := readCgroupMemoryMaxFrom(v2, v1); got != 4<<30 {
		t.Fatalf("v2 limit: got %d, want %d", got, int64(4<<30))
	}
}
