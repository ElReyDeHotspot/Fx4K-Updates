package main

import (
	"context"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

type WarpRequest struct {
	Action        string `json:"action"`
	TermsAccepted bool   `json:"tos_accepted"`
}

// A private, bounded subprocess avoids depending on a firmware timeout applet.
// wgcf can print credentials, so neither output stream is forwarded or logged.
func runWarp(r WarpRequest) error {
	if e := rootCheck(); e != nil {
		return e
	}
	root := os.Getenv("QM_ROOT")
	run := os.Getenv("QM_RUN")
	if !filepath.IsAbs(root) || !filepath.IsAbs(run) {
		return fmt.Errorf("private account directories unavailable")
	}
	account := filepath.Join(root, "state", "wireguard", "account.toml")
	args := []string{"--config", account}
	seconds := 90
	switch r.Action {
	case "register":
		if !r.TermsAccepted {
			return fmt.Errorf("accept Cloudflare consumer terms before registration")
		}
		if _, e := os.Lstat(account); !os.IsNotExist(e) {
			return fmt.Errorf("an account is already stored")
		}
		args = append(args, "register", "--accept-tos")
	case "update", "generate":
		info, e := os.Lstat(account)
		if e != nil || !info.Mode().IsRegular() {
			return fmt.Errorf("a private account is required")
		}
		args = append(args, r.Action)
		if r.Action == "generate" {
			seconds = 45
			args = append(args, "--profile", filepath.Join(run, "wgcf-generated.conf"), "--keepalive", "25")
		}
	default:
		return fmt.Errorf("unsupported WARP account action")
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Duration(seconds)*time.Second)
	defer cancel()
	c := exec.CommandContext(ctx, filepath.Join(root, "state", "wireguard-tools", "bin", "wgcf"), args...)
	c.Stdout = io.Discard
	c.Stderr = io.Discard
	if c.Run() != nil {
		return fmt.Errorf("WARP account operation did not complete")
	}
	return nil
}
