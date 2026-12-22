package main

import (
	"os"
	"strconv"
	"strings"
)

// defaultGoMemoryLimit is used when the container limit is unknown (local runs): the 2Gi-era fallback.
const defaultGoMemoryLimit int64 = 1536 << 20

// readCgroupMemoryMax returns the container memory limit in bytes (cgroup v2, then v1), or 0 if unknown.
func readCgroupMemoryMax() int64 {
	return readCgroupMemoryMaxFrom("/sys/fs/cgroup/memory.max", "/sys/fs/cgroup/memory/memory.limit_in_bytes")
}

func readCgroupMemoryMaxFrom(paths ...string) int64 {
	for _, f := range paths {
		raw, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		v, err := strconv.ParseInt(strings.TrimSpace(string(raw)), 10, 64)
		if err == nil && v > 0 && v < 1<<50 {
			return v
		}
	}
	return 0
}

// goMemoryLimit keeps the Go heap at 75% of the container limit (2Gi -> 1.5GiB, 4Gi -> 3GiB),
// leaving headroom for gcsfuse buffers, runtime stacks, and off-heap OS allocations.
func goMemoryLimit(containerBytes int64) int64 {
	if containerBytes <= 0 {
		return defaultGoMemoryLimit
	}
	return (containerBytes / 4) * 3
}
