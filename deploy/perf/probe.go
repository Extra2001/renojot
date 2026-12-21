// The benchmark build overlays this file into package main. No HTTP listener,
// endpoint or runtime instrumentation is added to the deployed executable.
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

func init() {
	go func() {
		start := time.Now()
		idle := os.Getenv("M6_IDLE") == "1"
		var m runtime.MemStats
		for {
			runtime.ReadMemStats(&m)
			status := statFields("/proc/self/status")
			stat := statFields("/sys/fs/cgroup/memory.stat")
			events := statFields("/sys/fs/cgroup/memory.events")
			cpu := statFields("/sys/fs/cgroup/cpu.stat")
			var disk int64
			files, err := os.ReadDir(os.TempDir())
			if err != nil {
				panic(err)
			}
			for _, f := range files {
				if info, err := os.Stat(filepath.Join(os.TempDir(), f.Name())); err == nil {
					disk += info.Size()
				}
			}
			fmt.Printf("M6 %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n",
				time.Now().UnixMilli(), status["VmRSS:"]*1024, status["VmHWM:"]*1024, m.HeapAlloc, m.HeapSys, m.NumGC,
				readNumber("memory.current"), readNumber("memory.peak"), stat["file"], events["oom"], events["oom_kill"], cpu["usage_usec"], disk, cpu["nr_throttled"])
			if idle && time.Since(start) > 3*time.Second {
				time.Sleep(2 * time.Second)
			} else {
				time.Sleep(25 * time.Millisecond)
			}
		}
	}()
}
func readNumber(name string) int64 {
	b, err := os.ReadFile("/sys/fs/cgroup/" + name)
	if err != nil {
		panic(err)
	}
	n, err := strconv.ParseInt(strings.TrimSpace(string(b)), 10, 64)
	if err != nil {
		panic(err)
	}
	return n
}
func statFields(path string) map[string]int64 {
	raw, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	out := make(map[string]int64)
	for _, line := range strings.Split(string(raw), "\n") {
		f := strings.Fields(line)
		if len(f) > 1 {
			out[f[0]], _ = strconv.ParseInt(f[1], 10, 64)
		}
	}
	return out
}
