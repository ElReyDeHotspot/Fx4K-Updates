// Strict, bounded network configuration parsing. Never execute profile hooks.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
)

func input(v any) error {
	d := json.NewDecoder(io.LimitReader(os.Stdin, 65537))
	d.DisallowUnknownFields()
	if err := d.Decode(v); err != nil {
		return fmt.Errorf("invalid configuration JSON")
	}
	var extra any
	if d.Decode(&extra) != io.EOF {
		return fmt.Errorf("provide one configuration object")
	}
	return nil
}
func output(v any, err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	if json.NewEncoder(os.Stdout).Encode(v) != nil {
		os.Exit(1)
	}
}
func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "choose a supported configuration action")
		os.Exit(1)
	}
	switch os.Args[1] {
	case "mode-status", "mode-apply", "wifi-status", "wifi-apply", "apn-status", "apn-apply":
		oemOperation(os.Args[1])
	case "warp-run":
		var r WarpRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := runWarp(r)
		output(map[string]bool{"success": e == nil}, e)
	case "dns-presets":
		output(dnsPresets, nil)
	case "dns-validate":
		var c DNSConfig
		if e := input(&c); e != nil {
			output(nil, e)
		}
		v, e := validateDNS(c)
		output(v, e)
	case "dns-test":
		var c DNSConfig
		if e := input(&c); e != nil {
			output(nil, e)
		}
		v, e := validateDNS(c)
		if e != nil {
			output(nil, e)
		}
		output(testDNS(v), nil)
	case "profile-import":
		var r ImportRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		v, e := importProfile(r)
		output(v, e)
	case "profile-validate":
		var p Profile
		if e := input(&p); e != nil {
			output(nil, e)
		}
		v, e := validateProfile(p)
		output(v, e)
	case "profile-public":
		var p Profile
		if e := input(&p); e != nil {
			output(nil, e)
		}
		output(publicProfile(p), nil)
	case "profile-runtime":
		var p Profile
		if e := input(&p); e != nil {
			output(nil, e)
		}
		v, e := validateProfile(p)
		if e != nil {
			output(nil, e)
		}
		output(map[string]any{"profile": v, "wireguard": wireguardConfig(v)}, nil)
	case "profile-export":
		var p Profile
		if e := input(&p); e != nil {
			output(nil, e)
		}
		v, e := validateProfile(p)
		if e != nil {
			output(nil, e)
		}
		output(map[string]string{"config": quickConfig(v)}, nil)
	case "profile-new-server":
		var p Profile
		if e := input(&p); e != nil {
			output(nil, e)
		}
		p.Role = "server"
		if p.PrivateKey == "" {
			p.PrivateKey, _ = newKey()
		}
		v, e := validateProfile(p)
		output(v, e)
	case "profile-add-peer":
		var r PeerRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		v, e := addPeer(r)
		output(v, e)
	case "profile-merge":
		var r MergeRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		v, e := mergeProfile(r)
		output(v, e)
	case "profile-edit-peer":
		var r struct {
			Profile  Profile `json:"profile"`
			Peer     Peer    `json:"peer"`
			ClearPSK bool    `json:"clear_psk"`
		}
		if e := input(&r); e != nil {
			output(nil, e)
		}
		found := false
		for i, p := range r.Profile.Peers {
			if p.PublicKey == r.Peer.PublicKey {
				found = true
				r.Peer.ClientPrivateKey = p.ClientPrivateKey
				if r.Peer.PresharedKey == "" && !r.ClearPSK {
					r.Peer.PresharedKey = p.PresharedKey
				}
				r.Profile.Peers[i] = r.Peer
			}
		}
		if !found {
			output(nil, fmt.Errorf("peer not found"))
		}
		v, e := validateProfile(r.Profile)
		output(v, e)
	case "profile-remove-peer":
		var r PeerExportRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		peers := []Peer{}
		for _, p := range r.Profile.Peers {
			if p.PublicKey != r.PublicKey {
				peers = append(peers, p)
			}
		}
		r.Profile.Peers = peers
		v, e := validateProfile(r.Profile)
		output(v, e)
	case "profile-export-peer":
		var r PeerExportRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		v, e := exportPeer(r)
		output(map[string]string{"config": v}, e)
	case "network-up":
		var r NetworkRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := networkUp(r)
		output(map[string]bool{"success": e == nil}, e)
	case "network-plan":
		var r NetworkRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		p, e := validateProfile(r.Profile)
		if e != nil {
			output(nil, e)
		}
		v, e := makePlan(p, r.Slot, nil)
		if e != nil {
			output(nil, e)
		}
		fw, e := nftPlan(p, r.Slot, v)
		output(map[string]any{"network": v, "firewall4": fw}, e)
	case "network-down":
		var r struct {
			Slot int `json:"slot"`
		}
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := networkDown(r.Slot)
		output(map[string]bool{"success": e == nil}, e)
	default:
		output(nil, fmt.Errorf("unsupported configuration action"))
	}
}
