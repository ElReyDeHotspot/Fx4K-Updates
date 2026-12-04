package main

import (
	"context"
	"errors"
	"golang.org/x/sys/unix"
	"net"
	"os"
	"runtime"
	"strconv"
)

// Socket creation occurs on one pinned thread; the process never moves namespaces.
func namespaceDial(ctx context.Context, _, _ string) (net.Conn, error) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	original, e := os.Open("/proc/self/task/" + strconv.Itoa(unix.Gettid()) + "/ns/net")
	if e != nil {
		return nil, e
	}
	defer original.Close()
	target, e := os.Open("/var/run/netns/qmi-speedify")
	if e != nil {
		return nil, e
	}
	defer target.Close()
	if e = unix.Setns(int(target.Fd()), unix.CLONE_NEWNET); e != nil {
		return nil, e
	}
	conn, dialErr := (&net.Dialer{}).DialContext(ctx, "tcp4", "127.0.0.1:9330")
	if unix.Setns(int(original.Fd()), unix.CLONE_NEWNET) != nil {
		if conn != nil {
			conn.Close()
		}
		// Never return an OS thread in the wrong namespace to the Go thread pool.
		os.Exit(1)
		return nil, errors.New("Could not restore network namespace")
	}
	return conn, dialErr
}
