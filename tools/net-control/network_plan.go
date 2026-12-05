package main

import (
	"fmt"
	"net/netip"
	"strconv"
)

const transportMark = "5326080"
const wgOwner = "QMI-WIREGUARD-1"

type NetworkRequest struct {
	Slot    int     `json:"slot"`
	Profile Profile `json:"profile"`
}
type IPCommand struct {
	Family int
	Args   []string
}
type FirewallChain struct {
	Family            int
	Table, Name, Hook string
	Rules             [][]string
}
type NetworkPlan struct {
	Interface   string
	Table       int
	Commands    []IPCommand
	Chains      []FirewallChain
	IPv6Blocked bool
}

func makePlan(p Profile, slot int, lan []netip.Prefix) (NetworkPlan, error) {
	plan := NetworkPlan{Interface: fmt.Sprintf("qmiwg%d", slot), Table: 52050 + slot}
	if slot < 1 || slot > 8 {
		return plan, fmt.Errorf("invalid profile slot")
	}
	addresses := map[int][]netip.Prefix{4: {}, 6: {}}
	routes := map[int][]netip.Prefix{4: {}, 6: {}}
	full := map[int]bool{}
	for _, s := range p.Addresses {
		x, _ := netip.ParsePrefix(s)
		family := 6
		if x.Addr().Is4() {
			family = 4
		}
		addresses[family] = append(addresses[family], x)
		for _, local := range lan {
			if x.Overlaps(local) {
				return plan, fmt.Errorf("tunnel addresses overlap the local LAN")
			}
		}
	}
	seen := map[string]bool{}
	for _, peer := range p.Peers {
		for _, s := range peer.AllowedIPs {
			x, _ := netip.ParsePrefix(s)
			family := 6
			if x.Addr().Is4() {
				family = 4
			}
			if x.Bits() == 0 {
				full[family] = true
			} else {
				for _, local := range lan {
					if x.Overlaps(local) {
						return plan, fmt.Errorf("peer routes overlap the local LAN")
					}
				}
			}
			if !seen[x.String()] {
				seen[x.String()] = true
				routes[family] = append(routes[family], x)
			}
		}
	}
	if p.Role == "client" && p.Routing == "split" && (full[4] || full[6]) {
		return plan, fmt.Errorf("split routing requires specific allowed networks, not default routes")
	}
	plan.IPv6Blocked = p.Role == "client" && full[4] && (!full[6] || len(addresses[6]) == 0)
	add := func(f int, a ...string) { plan.Commands = append(plan.Commands, IPCommand{f, a}) }
	for _, family := range []int{4, 6} {
		// Native cellular policy rejects packets marked from an unfamiliar ingress.
		// Route decrypted traffic before those vendor rules; filter permissions
		// below still decide whether a peer can reach LAN, router or Internet.
		add(family, "rule", "add", "pref", strconv.Itoa(708+slot*20), "protocol", "99", "iif", plan.Interface, "lookup", "main")
		for _, a := range addresses[family] {
			add(family, "addr", "replace", a.String(), "dev", plan.Interface)
		}
		table := strconv.Itoa(plan.Table)
		if p.Role == "server" {
			for _, x := range routes[family] {
				if x.Bits() == 0 {
					return plan, fmt.Errorf("server peer allowed IPs must identify client networks")
				}
				add(family, "route", "replace", x.String(), "dev", plan.Interface, "proto", "99")
				add(family, "route", "replace", x.String(), "dev", plan.Interface, "table", table, "proto", "99")
			}
			add(family, "rule", "add", "pref", strconv.Itoa(709+slot*20), "protocol", "99", "lookup", table)
		}
		if p.Role == "client" {
			for _, x := range routes[family] {
				if len(addresses[family]) > 0 {
					add(family, "route", "replace", x.String(), "dev", plan.Interface, "table", table, "proto", "99")
				}
			}
			if family == 6 && plan.IPv6Blocked {
				add(6, "route", "replace", "unreachable", "default", "table", table, "proto", "99")
			}
			if len(routes[family]) > 0 && len(addresses[family]) > 0 || family == 6 && plan.IPv6Blocked {
				pref := 700 + slot*20
				for i, a := range addresses[family] {
					bits := 128
					if family == 4 {
						bits = 32
					}
					add(family, "rule", "add", "pref", strconv.Itoa(pref+i), "protocol", "99", "from", netip.PrefixFrom(a.Addr(), bits).String(), "lookup", table)
				}
				add(family, "rule", "add", "pref", strconv.Itoa(pref+9), "protocol", "99", "lookup", "52", "suppress_prefixlength", "0")
				if p.Routing == "lan" {
					add(family, "rule", "add", "pref", strconv.Itoa(pref+10), "protocol", "99", "iif", "br-lan", "lookup", "main", "suppress_prefixlength", "0")
					add(family, "rule", "add", "pref", strconv.Itoa(pref+11), "protocol", "99", "iif", "br-lan", "lookup", table)
				} else if p.Routing == "router-lan" {
					add(family, "rule", "add", "pref", strconv.Itoa(pref+10), "protocol", "99", "lookup", "main", "suppress_prefixlength", "0")
					add(family, "rule", "add", "pref", strconv.Itoa(pref+11), "protocol", "99", "not", "fwmark", transportMark, "lookup", table)
				} else {
					for i, x := range routes[family] {
						if i > 8 {
							return plan, fmt.Errorf("split routing supports up to nine prefixes per address family")
						}
						add(family, "rule", "add", "pref", strconv.Itoa(pref+11+i), "protocol", "99", "to", x.String(), "lookup", table)
					}
				}
			}
		}
	}
	for _, family := range []int{4, 6} {
		chain := FirewallChain{Family: family, Table: "filter", Name: fmt.Sprintf("QMI_WG%dF", slot), Hook: "FORWARD"}
		input := FirewallChain{Family: family, Table: "filter", Name: fmt.Sprintf("QMI_WG%dI", slot), Hook: "INPUT"}
		input.Rules = append(input.Rules, []string{"-i", plan.Interface, "-m", "conntrack", "--ctstate", "ESTABLISHED,RELATED", "-j", "ACCEPT"})
		nat := FirewallChain{Family: family, Table: "nat", Name: fmt.Sprintf("QMI_WG%dN", slot), Hook: "POSTROUTING"}
		if p.Role == "client" {
			if len(addresses[family]) > 0 {
				chain.Rules = append(chain.Rules, []string{"-i", "br-lan", "-o", plan.Interface, "-j", "ACCEPT"}, []string{"-i", plan.Interface, "-o", "br-lan", "-m", "conntrack", "--ctstate", "ESTABLISHED,RELATED", "-j", "ACCEPT"})
				nat.Rules = append(nat.Rules, []string{"-o", plan.Interface, "-j", "MASQUERADE"})
			}
			if p.KillSwitch {
				chain.Rules = append(chain.Rules, []string{"-i", "br-lan", "-o", "br-lan", "-j", "RETURN"}, []string{"-i", "br-lan", "-o", "qmi-ts0", "-j", "RETURN"}, []string{"-i", "br-lan", "-o", "zt+", "-j", "RETURN"})
				for _, x := range routes[family] {
					chain.Rules = append(chain.Rules, []string{"-i", "br-lan", "-d", x.String(), "!", "-o", plan.Interface, "-j", "REJECT"})
				}
				if family == 6 && plan.IPv6Blocked {
					chain.Rules = append(chain.Rules, []string{"-i", "br-lan", "!", "-o", plan.Interface, "-j", "REJECT"})
				}
			}
		} else {
			if p.AllowLAN {
				chain.Rules = append(chain.Rules, []string{"-i", plan.Interface, "-o", "br-lan", "-j", "ACCEPT"}, []string{"-i", "br-lan", "-o", plan.Interface, "-j", "ACCEPT"})
			}
			if p.AllowInternet {
				chain.Rules = append(chain.Rules, []string{"-i", plan.Interface, "!", "-o", "br-lan", "-j", "ACCEPT"}, []string{"-o", plan.Interface, "-m", "conntrack", "--ctstate", "ESTABLISHED,RELATED", "-j", "ACCEPT"})
				for _, a := range routes[family] {
					nat.Rules = append(nat.Rules, []string{"-s", a.String(), "-o", "br-lan", "-j", "RETURN"}, []string{"-s", a.String(), "!", "-o", plan.Interface, "-j", "MASQUERADE"})
				}
			}
		}
		if p.ListenPort > 0 {
			input.Rules = append(input.Rules, []string{"-p", "udp", "--dport", strconv.Itoa(p.ListenPort), "-j", "ACCEPT"})
		}
		if p.AllowManagement {
			for _, port := range []string{"22", "80", "222", "8080"} {
				input.Rules = append(input.Rules, []string{"-i", plan.Interface, "-p", "tcp", "--dport", port, "-j", "ACCEPT"})
			}
			for _, proto := range []string{"udp", "tcp"} {
				input.Rules = append(input.Rules, []string{"-i", plan.Interface, "-p", proto, "--dport", "53", "-j", "ACCEPT"})
			}
			proto := "icmp"
			if family == 6 {
				proto = "ipv6-icmp"
			}
			input.Rules = append(input.Rules, []string{"-i", plan.Interface, "-p", proto, "-j", "ACCEPT"})
		}
		chain.Rules = append(chain.Rules, []string{"-i", plan.Interface, "-j", "DROP"}, []string{"-o", plan.Interface, "-j", "DROP"})
		input.Rules = append(input.Rules, []string{"-i", plan.Interface, "-j", "DROP"})
		plan.Chains = append(plan.Chains, chain, input, nat)
	}
	return plan, nil
}
