package main

import (
	"encoding/json"
	"net/netip"
	"strings"
	"testing"
)

func goodClient() Profile { p := testProfile(); p.PublicEndpoint = ""; p.Routing = "lan"; return p }
func TestPlanIsolatedTablesAndNoMangle(t *testing.T) {
	p := goodClient()
	plan, e := makePlan(p, 1, []netip.Prefix{netip.MustParsePrefix("192.168.1.1/24")})
	if e != nil {
		t.Fatal(e)
	}
	if plan.Table != 52051 || plan.Interface != "qmiwg1" {
		t.Fatal(plan)
	}
	for _, c := range plan.Chains {
		if c.Table == "mangle" {
			t.Fatal("mangle must remain untouched")
		}
	}
	for _, c := range plan.Commands {
		s := strings.Join(c.Args, " ")
		if strings.Contains(s, "route replace default") && !strings.Contains(s, "table 52051") {
			t.Fatal(s)
		}
		if strings.Contains(s, "rule add") && !strings.Contains(s, "protocol 99") {
			t.Fatal(s)
		}
	}
}
func TestIPv4DefaultBlocksIPv6Bypass(t *testing.T) {
	p := goodClient()
	p.Addresses = p.Addresses[:1]
	p.Peers[0].AllowedIPs = []string{"0.0.0.0/0"}
	plan, e := makePlan(p, 2, nil)
	if e != nil || !plan.IPv6Blocked {
		t.Fatal(plan, e)
	}
	found := false
	for _, c := range plan.Commands {
		if c.Family == 6 && strings.Contains(strings.Join(c.Args, " "), "unreachable default table 52052") {
			found = true
		}
	}
	if !found {
		t.Fatal("missing IPv6 unreachable route")
	}
}
func TestRouteOverlapAndSlotsRejected(t *testing.T) {
	p := goodClient()
	if _, e := makePlan(p, 9, nil); e == nil {
		t.Fatal("slot")
	}
	p.Addresses = []string{"192.168.1.5/32"}
	if _, e := makePlan(p, 1, []netip.Prefix{netip.MustParsePrefix("192.168.1.0/24")}); e == nil {
		t.Fatal("overlap")
	}
	p = goodClient()
	p.Peers[0].AllowedIPs = []string{"192.168.1.0/24"}
	if _, e := makePlan(p, 1, []netip.Prefix{netip.MustParsePrefix("192.168.1.0/24")}); e == nil {
		t.Fatal("route overlap")
	}
}
func TestSplitRejectsDefaultsAndServerDefaultPeer(t *testing.T) {
	p := goodClient()
	p.Routing = "split"
	if _, e := makePlan(p, 1, nil); e == nil {
		t.Fatal("split default")
	}
	p.Role = "server"
	p.ListenPort = 51820
	if _, e := makePlan(p, 1, nil); e == nil {
		t.Fatal("server default peer")
	}
}
func TestServerPermissionsHaveExplicitDrops(t *testing.T) {
	p := goodClient()
	p.Role = "server"
	p.ListenPort = 51820
	p.Peers[0].AllowedIPs = []string{"10.77.0.2/32"}
	plan, e := makePlan(p, 1, nil)
	if e != nil {
		t.Fatal(e)
	}
	for _, c := range plan.Chains {
		if c.Table == "filter" {
			b, _ := json.Marshal(c.Rules)
			if !strings.Contains(string(b), "DROP") {
				t.Fatal("missing tunnel isolation")
			}
		}
	}
}
func TestProfileMergePreservesSecretsAndRestrictsFields(t *testing.T) {
	p := goodClient()
	psk, _ := newKey()
	p.Peers[0].PresharedKey = psk
	q, e := mergeProfile(MergeRequest{p, map[string]any{"boot": true, "name": "Updated", "dns": []any{"1.1.1.1"}}})
	if e != nil || !q.Boot || q.PrivateKey != p.PrivateKey || q.Peers[0].PresharedKey != psk {
		t.Fatal(e)
	}
	if _, e := mergeProfile(MergeRequest{p, map[string]any{"private_key": "bad"}}); e == nil {
		t.Fatal("secret replacement")
	}
}
func TestVPNDNSMustStayInsideTunnel(t *testing.T) {
	p := goodClient()
	p.UseDNS = true
	p.DNS = []string{"1.1.1.1", "2606:4700:4700::1111"}
	if _, e := validateProfile(p); e != nil {
		t.Fatal(e)
	}
	p.Peers[0].AllowedIPs = []string{"10.77.0.1/32"}
	if _, e := validateProfile(p); e == nil {
		t.Fatal("DNS could escape allowed routes")
	}
	p = goodClient()
	p.UseDNS = true
	p.DNS = []string{"2606:4700:4700::1111"}
	p.Addresses = p.Addresses[:1]
	if _, e := validateProfile(p); e == nil {
		t.Fatal("missing DNS tunnel family")
	}
}
func TestNativeFirewallRulesPreserveMarksAndTTLs(t *testing.T) {
	p := goodClient()
	p.Role = "server"
	p.AllowInternet = true
	p.Peers[0].AllowedIPs = []string{"10.77.0.2/32", "fd42:77::2/128"}
	plan, e := makePlan(p, 1, nil)
	if e != nil {
		t.Fatal(e)
	}
	chains, e := nftPlan(p, 1, plan)
	if e != nil {
		t.Fatal(e)
	}
	b, _ := json.Marshal(chains)
	s := string(b)
	for _, bad := range []string{"mark set", "ttl set", "hoplimit set", "flush ruleset"} {
		if strings.Contains(s, bad) {
			t.Fatal(bad)
		}
	}
	if !strings.Contains(s, "ct status snat") || !strings.Contains(s, "ct original ip saddr 10.77.0.2/32") {
		t.Fatal("missing scoped native return path")
	}
}
func TestServerCannotReplaceLANRoutes(t *testing.T) {
	p := goodClient()
	p.Role = "server"
	p.Peers[0].AllowedIPs = []string{"192.168.1.0/24"}
	if _, e := makePlan(p, 1, []netip.Prefix{netip.MustParsePrefix("192.168.1.1/24")}); e == nil {
		t.Fatal("server peer route replaced LAN")
	}
}
