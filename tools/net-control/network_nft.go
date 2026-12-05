package main

import (
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
)

type nftChain struct {
	Name, Hook string
	Rules      []string
}

func nftNames(slot int) []nftChain {
	return []nftChain{{fmt.Sprintf("qmi_wg%d_fwd", slot), "forward", nil}, {fmt.Sprintf("qmi_wg%d_input", slot), "input", nil}, {fmt.Sprintf("qmi_wg%d_return", slot), "mangle_prerouting", nil}}
}
func nftState(name string) ([]map[string]any, error) {
	s, e := command("nft", "-j", "list", "chain", "inet", "fw4", name)
	if e != nil {
		return nil, e
	}
	var v struct {
		Items []map[string]any `json:"nftables"`
	}
	e = json.Unmarshal([]byte(s), &v)
	return v.Items, e
}
func nftOwned(items []map[string]any) bool {
	for _, item := range items {
		c, _ := item["chain"].(map[string]any)
		if c["comment"] == wgOwner {
			return true
		}
	}
	return false
}
func nftJumps(items []map[string]any, target string) []string {
	out := []string{}
	for _, item := range items {
		r, _ := item["rule"].(map[string]any)
		if r["comment"] != wgOwner {
			continue
		}
		expr, _ := r["expr"].([]any)
		for _, x := range expr {
			v, _ := x.(map[string]any)
			j, _ := v["jump"].(map[string]any)
			if j["target"] == target {
				if n, ok := r["handle"].(float64); ok && n > 0 {
					out = append(out, strconv.FormatUint(uint64(n), 10))
				}
			}
		}
	}
	return out
}
func nftFilter(family int, args []string) (string, error) {
	f := "ipv4"
	if family == 6 {
		f = "ipv6"
	}
	out := []string{"meta nfproto " + f}
	proto := ""
	neg := false
	for i := 0; i < len(args); i++ {
		a := args[i]
		if a == "!" {
			neg = true
			continue
		}
		next := func() (string, error) {
			i++
			if i >= len(args) {
				return "", fmt.Errorf("incomplete firewall expression")
			}
			return args[i], nil
		}
		switch a {
		case "-i", "-o":
			v, e := next()
			if e != nil {
				return "", e
			}
			field := "iifname"
			if a == "-o" {
				field = "oifname"
			}
			op := ""
			if neg {
				op = "!= "
				neg = false
			}
			v = strings.ReplaceAll(v, "+", "*")
			out = append(out, field+" "+op+strconv.Quote(v))
		case "-d":
			v, e := next()
			if e != nil {
				return "", e
			}
			field := "ip"
			if family == 6 {
				field = "ip6"
			}
			out = append(out, field+" daddr "+v)
		case "-p":
			v, e := next()
			if e != nil {
				return "", e
			}
			proto = v
			out = append(out, "meta l4proto "+v)
		case "--dport":
			v, e := next()
			if e != nil || proto != "tcp" && proto != "udp" {
				return "", fmt.Errorf("invalid port expression")
			}
			out = append(out, proto+" dport "+v)
		case "-m":
			v, e := next()
			if e != nil || v != "conntrack" {
				return "", fmt.Errorf("unsupported firewall match")
			}
		case "--ctstate":
			v, e := next()
			if e != nil {
				return "", e
			}
			out = append(out, "ct state "+strings.ToLower(v))
		case "-j":
			v, e := next()
			if e != nil {
				return "", e
			}
			switch v {
			case "ACCEPT", "DROP", "RETURN", "REJECT":
				out = append(out, strings.ToLower(v))
			default:
				return "", fmt.Errorf("unsupported firewall verdict")
			}
		default:
			return "", fmt.Errorf("unsupported firewall expression")
		}
	}
	return strings.Join(out, " "), nil
}
func nftPlan(p Profile, slot int, plan NetworkPlan) ([]nftChain, error) {
	chains := nftNames(slot)
	for _, c := range plan.Chains {
		if c.Table != "filter" {
			continue
		}
		index := 0
		if c.Hook == "INPUT" {
			index = 1
		}
		for _, rule := range c.Rules {
			s, e := nftFilter(c.Family, rule)
			if e != nil {
				return nil, e
			}
			chains[index].Rules = append(chains[index].Rules, s)
		}
	}
	if p.Role == "server" && p.AllowInternet {
		seen := map[string]bool{}
		for _, peer := range p.Peers {
			for _, prefix := range peer.AllowedIPs {
				if seen[prefix] {
					continue
				}
				seen[prefix] = true
				family := "ip"
				nf := "ipv4"
				if strings.Contains(prefix, ":") {
					family = "ip6"
					nf = "ipv6"
				}
				chains[2].Rules = append(chains[2].Rules, "meta nfproto "+nf+" iifname != "+strconv.Quote(plan.Interface)+" ct state established,related ct status snat ct original "+family+" saddr "+prefix+" accept")
			}
		}
	}
	return chains, nil
}
func ensureNFT(p Profile, slot int, plan NetworkPlan) error {
	if _, e := command("nft", "list", "table", "inet", "fw4"); e != nil {
		return nil
	}
	chains, e := nftPlan(p, slot, plan)
	if e != nil {
		return e
	}
	var batch strings.Builder
	for _, c := range chains {
		items, e := nftState(c.Name)
		if e == nil {
			if !nftOwned(items) {
				return fmt.Errorf("another service owns a WireGuard firewall4 chain")
			}
			fmt.Fprintf(&batch, "flush chain inet fw4 %s\n", c.Name)
		} else {
			fmt.Fprintf(&batch, "add chain inet fw4 %s { comment %q; }\n", c.Name, wgOwner)
		}
		hook, e := nftState(c.Hook)
		if e != nil {
			return fmt.Errorf("required native firewall4 hook is unavailable")
		}
		for _, r := range c.Rules {
			fmt.Fprintf(&batch, "add rule inet fw4 %s %s\n", c.Name, r)
		}
		if len(nftJumps(hook, c.Name)) == 0 {
			fmt.Fprintf(&batch, "insert rule inet fw4 %s jump %s comment %q\n", c.Hook, c.Name, wgOwner)
		}
	}
	return inputCommand("nft", []string{"-f", "-"}, batch.String())
}
func removeNFT(slot int) error {
	if _, e := command("nft", "list", "table", "inet", "fw4"); e != nil {
		return nil
	}
	var batch strings.Builder
	for _, c := range nftNames(slot) {
		items, e := nftState(c.Name)
		if e != nil {
			continue
		}
		if !nftOwned(items) {
			return fmt.Errorf("foreign firewall4 chain retained")
		}
		hook, e := nftState(c.Hook)
		if e != nil {
			return e
		}
		for _, handle := range nftJumps(hook, c.Name) {
			fmt.Fprintf(&batch, "delete rule inet fw4 %s handle %s\n", c.Hook, handle)
		}
		fmt.Fprintf(&batch, "flush chain inet fw4 %s\ndelete chain inet fw4 %s\n", c.Name, c.Name)
	}
	if batch.Len() == 0 {
		return nil
	}
	return inputCommand("nft", []string{"-f", "-"}, batch.String())
}
func snapshotNFT(slot int) ([]string, bool) {
	if _, e := command("nft", "list", "table", "inet", "fw4"); e != nil {
		return []string{"no-fw4"}, true
	}
	out := []string{}
	for _, c := range nftNames(slot) {
		s, e := command("nft", "list", "chain", "inet", "fw4", c.Name)
		if e != nil {
			return nil, false
		}
		items, e := nftState(c.Hook)
		if e != nil || len(nftJumps(items, c.Name)) == 0 {
			return nil, false
		}
		out = append(out, s)
	}
	return out, true
}
