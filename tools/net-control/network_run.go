package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
)

// Stable readback excludes counters, handshake timestamps and address lifetimes.
func networkSnapshot(plan NetworkPlan) string {
	parts := []any{}
	links, e := jsonCommand("ip", "-j", "addr", "show")
	if e != nil {
		return ""
	}
	for _, link := range links {
		name, _ := link["ifname"].(string)
		if name != plan.Interface && name != "br-lan" && name != "qmwan0" && !strings.HasPrefix(name, "rmnet_data") {
			continue
		}
		parts = append(parts, []any{name, link["mtu"], link["ifalias"]})
		addresses, _ := link["addr_info"].([]any)
		for _, v := range addresses {
			a, _ := v.(map[string]any)
			parts = append(parts, []any{a["local"], a["prefixlen"], a["scope"]})
		}
	}
	for _, f := range []int{4, 6} {
		for _, args := range [][]string{{af(f), "-j", "rule", "show"}, {af(f), "-j", "route", "show", "table", "all", "proto", "99"}} {
			s, e := command("ip", args...)
			if e != nil {
				return ""
			}
			var decoded []map[string]any
			if json.Unmarshal([]byte(s), &decoded) != nil {
				return ""
			}
			canonical := []string{}
			for _, value := range decoded {
				// The vendor mirrors main-table routes into cellular tables 3/4.
				// Those asynchronous copies are not this profile's route ownership.
				if args[2] == "route" && value["table"] != nil && fmt.Sprint(value["table"]) != "main" && fmt.Sprint(value["table"]) != strconv.Itoa(plan.Table) {
					continue
				}
				delete(value, "expires")
				delete(value, "cache")
				b, _ := json.Marshal(value)
				canonical = append(canonical, string(b))
			}
			sort.Strings(canonical)
			parts = append(parts, canonical)
		}
	}
	for _, c := range plan.Chains {
		s, e := command(tool(c.Family), "-t", c.Table, "-S", c.Name)
		if e != nil {
			return ""
		}
		if _, e = command(tool(c.Family), "-t", c.Table, "-C", c.Hook, "-m", "comment", "--comment", wgOwner, "-j", c.Name); e != nil {
			return ""
		}
		parts = append(parts, s)
	}
	for _, field := range []string{"public-key", "peers", "allowed-ips", "fwmark"} {
		s, e := command("wg", "show", plan.Interface, field)
		if e != nil {
			return ""
		}
		if field == "peers" || field == "allowed-ips" {
			lines := strings.Split(strings.TrimSpace(s), "\n")
			for i, line := range lines {
				fields := strings.Fields(line)
				if len(fields) > 1 {
					sort.Strings(fields[1:])
				}
				lines[i] = strings.Join(fields, " ")
			}
			sort.Strings(lines)
			s = strings.Join(lines, "\n")
		}
		parts = append(parts, s)
	}
	slot := plan.Table - 52050
	nft, ok := snapshotNFT(slot)
	if !ok {
		return ""
	}
	parts = append(parts, nft)
	b, _ := json.Marshal(parts)
	if os.Getenv("QM_NET_DIAGNOSTICS") == "1" {
		os.WriteFile(filepath.Join(os.Getenv("QM_RUN"), "snapshot-"+plan.Interface+".json"), b, 0600)
	}
	return fmt.Sprintf("%x", sha256.Sum256(b))
}

func command(name string, args ...string) (string, error) {
	c := exec.Command(name, args...)
	b, e := c.Output()
	if e != nil {
		return "", fmt.Errorf("%s operation failed", name)
	}
	return string(b), nil
}
func inputCommand(name string, args []string, data string) error {
	c := exec.Command(name, args...)
	c.Stdin = strings.NewReader(data)
	if c.Run() != nil {
		return fmt.Errorf("%s transaction failed", name)
	}
	return nil
}
func jsonCommand(name string, args ...string) ([]map[string]any, error) {
	s, e := command(name, args...)
	if e != nil {
		return nil, e
	}
	var values []map[string]any
	e = json.Unmarshal([]byte(s), &values)
	return values, e
}
func rootCheck() error {
	if runtime.GOOS != "linux" || os.Geteuid() != 0 {
		return fmt.Errorf("network operations require the router root environment")
	}
	return nil
}
func lanPrefixes() []netip.Prefix {
	result := []netip.Prefix{}
	v, e := net.InterfaceByName("br-lan")
	if e != nil {
		return result
	}
	a, _ := v.Addrs()
	for _, s := range a {
		p, e := netip.ParsePrefix(s.String())
		if e == nil && !p.Addr().IsLinkLocalUnicast() {
			result = append(result, p)
		}
	}
	return result
}
func af(family int) string {
	if family == 6 {
		return "-6"
	}
	return "-4"
}
func protoOwned(v any) bool { return fmt.Sprint(v) == "99" }
func ruleCheck(family, lo, hi int) error {
	rules, e := jsonCommand("ip", af(family), "-j", "rule", "show")
	if e != nil {
		return e
	}
	for _, r := range rules {
		p, _ := r["priority"].(float64)
		if int(p) >= lo && int(p) <= hi && !protoOwned(r["protocol"]) {
			return fmt.Errorf("another service owns a required routing priority")
		}
	}
	return nil
}
func deleteRules(family, lo, hi int) {
	rules, e := jsonCommand("ip", af(family), "-j", "rule", "show")
	if e != nil {
		return
	}
	for _, r := range rules {
		p, _ := r["priority"].(float64)
		if int(p) >= lo && int(p) <= hi && protoOwned(r["protocol"]) {
			command("ip", af(family), "rule", "del", "pref", strconv.Itoa(int(p)), "protocol", "99")
		}
	}
}
func tableSafe(family, table int) error {
	routes, e := jsonCommand("ip", af(family), "-j", "route", "show", "table", "all")
	if e != nil {
		return e
	}
	for _, r := range routes {
		if fmt.Sprint(r["table"]) == strconv.Itoa(table) && !protoOwned(r["protocol"]) {
			return fmt.Errorf("another service owns the VPN routing table")
		}
	}
	return nil
}
func ensureCommonRules() error {
	for _, f := range []int{4, 6} {
		if e := ruleCheck(f, 640, 640); e != nil {
			return e
		}
		if e := ruleCheck(f, 660, 691); e != nil {
			return e
		}
		deleteRules(f, 640, 640)
		deleteRules(f, 660, 691)
		if _, e := command("ip", af(f), "rule", "add", "pref", "640", "protocol", "99", "fwmark", transportMark, "lookup", "main"); e != nil {
			return e
		}
		links, _ := jsonCommand("ip", af(f), "-j", "addr", "show")
		n := 0
		for _, link := range links {
			name, _ := link["ifname"].(string)
			if !(strings.HasPrefix(name, "rmnet_data") || name == "qmwan0") {
				continue
			}
			addresses, _ := link["addr_info"].([]any)
			for _, v := range addresses {
				a, _ := v.(map[string]any)
				if a["scope"] != "global" {
					continue
				}
				address, _ := a["local"].(string)
				if address == "" || n >= 32 {
					continue
				}
				bits := "/32"
				if f == 6 {
					bits = "/128"
				}
				if _, e := command("ip", af(f), "rule", "add", "pref", strconv.Itoa(660+n), "protocol", "99", "from", address+bits, "lookup", "main"); e != nil {
					return e
				}
				n++
			}
		}
	}

	return nil
}
func tool(f int) string {
	if f == 6 {
		return "ip6tables"
	}
	return "iptables"
}
func ensureChain(c FirewallChain) error {
	t := tool(c.Family)
	if _, e := command(t, "-t", c.Table, "-S", c.Name); e == nil {
		if _, e = command(t, "-t", c.Table, "-C", c.Name, "-m", "comment", "--comment", wgOwner, "-j", "RETURN"); e != nil {
			return fmt.Errorf("another service owns a VPN firewall chain")
		}
	}
	var s strings.Builder
	fmt.Fprintf(&s, "*%s\n:%s - [0:0]\n-F %s\n", c.Table, c.Name, c.Name)
	for _, r := range c.Rules {
		fmt.Fprintf(&s, "-A %s %s\n", c.Name, strings.Join(r, " "))
	}
	fmt.Fprintf(&s, "-A %s -m comment --comment %s -j RETURN\nCOMMIT\n", c.Name, wgOwner)
	if e := inputCommand(t+"-restore", []string{"--noflush", "-w", "3"}, s.String()); e != nil {
		return e
	}
	if _, e := command(t, "-t", c.Table, "-C", c.Hook, "-m", "comment", "--comment", wgOwner, "-j", c.Name); e != nil {
		_, e = command(t, "-t", c.Table, "-I", c.Hook, "1", "-m", "comment", "--comment", wgOwner, "-j", c.Name)
		return e
	}
	return nil
}
func removeChain(c FirewallChain) error {
	t := tool(c.Family)
	if _, e := command(t, "-t", c.Table, "-S", c.Name); e != nil {
		return nil
	}
	if _, e := command(t, "-t", c.Table, "-C", c.Name, "-m", "comment", "--comment", wgOwner, "-j", "RETURN"); e != nil {
		return fmt.Errorf("foreign chain retained")
	}
	for n := 0; n < 8; n++ {
		if _, e := command(t, "-t", c.Table, "-C", c.Hook, "-m", "comment", "--comment", wgOwner, "-j", c.Name); e != nil {
			break
		}
		if _, e := command(t, "-t", c.Table, "-D", c.Hook, "-m", "comment", "--comment", wgOwner, "-j", c.Name); e != nil {
			return e
		}
	}
	if _, e := command(t, "-t", c.Table, "-F", c.Name); e != nil {
		return e
	}
	_, e := command(t, "-t", c.Table, "-X", c.Name)
	return e
}
func networkUp(r NetworkRequest) error {
	if e := rootCheck(); e != nil {
		return e
	}
	p, e := validateProfile(r.Profile)
	if e != nil {
		return e
	}
	plan, e := makePlan(p, r.Slot, lanPrefixes())
	if e != nil {
		return e
	}
	interfaces, _ := net.Interfaces()
	for _, iface := range interfaces {
		if iface.Name == plan.Interface || !(strings.HasPrefix(iface.Name, "qmiwg") || iface.Name == "qmi-ts0" || strings.HasPrefix(iface.Name, "zt")) {
			continue
		}
		addresses, _ := iface.Addrs()
		for _, value := range addresses {
			other, e := netip.ParsePrefix(value.String())
			if e != nil || other.Addr().IsLinkLocalUnicast() {
				continue
			}
			for _, s := range p.Addresses {
				a, _ := netip.ParsePrefix(s)
				if a.Overlaps(other) {
					return fmt.Errorf("tunnel addresses overlap another VPN interface")
				}
			}
			if p.Role == "server" {
				for _, peer := range p.Peers {
					for _, s := range peer.AllowedIPs {
						a, _ := netip.ParsePrefix(s)
						if a.Overlaps(other) {
							return fmt.Errorf("server peer networks overlap another VPN interface")
						}
					}
				}
			}
		}
	}
	if p.Role == "server" {
		for _, family := range []int{4, 6} {
			existing, e := jsonCommand("ip", af(family), "-j", "route", "show", "table", "main")
			if e != nil {
				return e
			}
			for _, c := range plan.Commands {
				if c.Family != family || len(c.Args) < 3 || c.Args[0] != "route" {
					continue
				}
				target, _ := netip.ParsePrefix(c.Args[2])
				for _, route := range existing {
					dst, _ := route["dst"].(string)
					if !strings.Contains(dst, "/") {
						if family == 4 {
							dst += "/32"
						} else {
							dst += "/128"
						}
					}
					old, e := netip.ParsePrefix(dst)
					if e == nil && target == old && !(protoOwned(route["protocol"]) && route["dev"] == plan.Interface) {
						return fmt.Errorf("a server peer route would replace an existing network route")
					}
				}
			}
		}
	}
	link, e := jsonCommand("ip", "-j", "link", "show", "dev", plan.Interface)
	if e != nil || len(link) != 1 {
		return fmt.Errorf("the userspace tunnel has not started")
	}
	alias, _ := link[0]["ifalias"].(string)
	if alias != wgOwner {
		return fmt.Errorf("the interface belongs to another service")
	}
	for _, f := range []int{4, 6} {
		if e = ruleCheck(f, 700+r.Slot*20, 719+r.Slot*20); e != nil {
			return e
		}
		if e = tableSafe(f, plan.Table); e != nil {
			return e
		}
	}
	dir := os.Getenv("QM_RUN")
	if dir == "" {
		return fmt.Errorf("private runtime directory unavailable")
	}
	statePath := filepath.Join(dir, fmt.Sprintf("wireguard-active-%d.json", r.Slot))
	profileBytes, _ := json.Marshal(p)
	digest := fmt.Sprintf("%x", sha256.Sum256(profileBytes))
	var previous struct {
		Digest   string `json:"config_digest"`
		Snapshot string `json:"snapshot"`
	}
	if b, e := os.ReadFile(statePath); e == nil {
		json.Unmarshal(b, &previous)
	}
	if previous.Digest == digest && previous.Snapshot != "" && networkSnapshot(plan) == previous.Snapshot {
		return nil
	}
	if _, e = command("ip", "link", "set", "dev", plan.Interface, "alias", wgOwner); e != nil {
		return e
	}
	if _, e = command("ip", "link", "set", "dev", plan.Interface, "mtu", strconv.Itoa(p.MTU), "up"); e != nil {
		return e
	}
	f, e := os.CreateTemp(dir, "wg-setconf-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	if _, e = f.WriteString(wireguardConfig(p)); e != nil {
		f.Close()
		return e
	}
	f.Close()
	pub, _ := command("wg", "show", plan.Interface, "public-key")
	if previous.Digest != digest || strings.TrimSpace(pub) != publicKey(p.PrivateKey) {
		if _, e = command("wg", "setconf", plan.Interface, f.Name()); e != nil {
			return fmt.Errorf("WireGuard configuration was not accepted")
		}
	}
	if e = ensureCommonRules(); e != nil {
		return e
	}
	for _, family := range []int{4, 6} {
		deleteRules(family, 700+r.Slot*20, 719+r.Slot*20)
		command("ip", af(family), "route", "flush", "table", strconv.Itoa(plan.Table), "proto", "99")
	}
	for _, c := range plan.Commands {
		if _, e = command("ip", append([]string{af(c.Family)}, c.Args...)...); e != nil {
			return e
		}
	}
	for _, c := range plan.Chains {
		if e = ensureChain(c); e != nil {
			return e
		}
	}
	if e = ensureNFT(p, r.Slot, plan); e != nil {
		return e
	}
	state := map[string]any{"schema": 1, "interface": plan.Interface, "table": plan.Table, "ipv6_blocked": plan.IPv6Blocked, "config_digest": digest, "snapshot": networkSnapshot(plan)}
	b, _ := json.Marshal(state)
	return os.WriteFile(filepath.Join(dir, fmt.Sprintf("wireguard-active-%d.json", r.Slot)), b, 0600)
}
func networkDown(slot int) error {
	if e := rootCheck(); e != nil {
		return e
	}
	if slot < 1 || slot > 8 {
		return fmt.Errorf("invalid profile slot")
	}
	iface := fmt.Sprintf("qmiwg%d", slot)
	table := 52050 + slot
	if e := removeNFT(slot); e != nil {
		return e
	}
	for _, family := range []int{4, 6} {
		deleteRules(family, 700+slot*20, 719+slot*20)
		command("ip", af(family), "route", "flush", "table", strconv.Itoa(table), "proto", "99")
		command("ip", af(family), "route", "flush", "dev", iface, "proto", "99")
		for _, v := range []struct{ suffix, table, hook string }{{"F", "filter", "FORWARD"}, {"I", "filter", "INPUT"}, {"N", "nat", "POSTROUTING"}} {
			if e := removeChain(FirewallChain{Family: family, Table: v.table, Name: fmt.Sprintf("QMI_WG%d%s", slot, v.suffix), Hook: v.hook}); e != nil {
				return e
			}
		}
	}
	os.Remove(filepath.Join(os.Getenv("QM_RUN"), fmt.Sprintf("wireguard-active-%d.json", slot)))
	others := false
	for n := 1; n <= 8; n++ {
		if n == slot {
			continue
		}
		if _, e := os.Stat(filepath.Join(os.Getenv("QM_RUN"), fmt.Sprintf("wireguard-active-%d.json", n))); e == nil {
			others = true
		}
	}
	if !others {
		for _, f := range []int{4, 6} {
			deleteRules(f, 640, 640)
			deleteRules(f, 660, 691)
		}
	}
	return nil
}
