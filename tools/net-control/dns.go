package main

import (
	"context"
	"fmt"
	"net"
	"net/netip"
	"strings"
	"time"
)

type DNSConfig struct {
	Schema   int      `json:"schema"`
	Mode     string   `json:"mode"`
	IPv4     []string `json:"ipv4"`
	IPv6     []string `json:"ipv6"`
	Redirect bool     `json:"redirect"`
}
type DNSPreset struct {
	ID          string   `json:"id"`
	Name        string   `json:"name"`
	IPv4        []string `json:"ipv4"`
	IPv6        []string `json:"ipv6"`
	Description string   `json:"description"`
}

var dnsPresets = []DNSPreset{
	{"cloudflare", "Cloudflare", []string{"1.1.1.1", "1.0.0.1"}, []string{"2606:4700:4700::1111", "2606:4700:4700::1001"}, "Standard public resolver"},
	{"google", "Google", []string{"8.8.8.8", "8.8.4.4"}, []string{"2001:4860:4860::8888", "2001:4860:4860::8844"}, "Standard public resolver"},
	{"quad9", "Quad9 Secure", []string{"9.9.9.9", "149.112.112.112"}, []string{"2620:fe::fe", "2620:fe::9"}, "Threat blocking"},
	{"cloudflare-malware", "Cloudflare: malware blocking", []string{"1.1.1.2", "1.0.0.2"}, []string{"2606:4700:4700::1112", "2606:4700:4700::1002"}, "Malware and phishing filtering"},
	{"cloudflare-family", "Cloudflare: family filtering", []string{"1.1.1.3", "1.0.0.3"}, []string{"2606:4700:4700::1113", "2606:4700:4700::1003"}, "Malware and adult-content filtering"},
}

func validDNSAddress(s string) (netip.Addr, error) {
	a, e := netip.ParseAddr(strings.TrimSpace(s))
	if e != nil || a.Zone() != "" || a.IsUnspecified() || a.IsMulticast() || a.IsLoopback() || a.IsLinkLocalUnicast() {
		return netip.Addr{}, fmt.Errorf("use unicast DNS IP addresses without ports or interface suffixes")
	}
	return a.Unmap(), nil
}
func validateDNS(c DNSConfig) (DNSConfig, error) {
	c.Schema = 1
	if c.Mode == "carrier" {
		c.IPv4 = []string{}
		c.IPv6 = []string{}
		c.Redirect = false
		return c, nil
	}
	if c.Mode != "manual" {
		found := false
		for _, p := range dnsPresets {
			if c.Mode == p.ID {
				c.IPv4 = append([]string{}, p.IPv4...)
				c.IPv6 = append([]string{}, p.IPv6...)
				found = true
				break
			}
		}
		if !found {
			return c, fmt.Errorf("choose carrier DNS, a preset or manual DNS")
		}
	}
	if len(c.IPv4) > 4 || len(c.IPv6) > 4 || len(c.IPv4)+len(c.IPv6) == 0 {
		return c, fmt.Errorf("provide one to four servers per address family")
	}
	for i, list := range [][]string{c.IPv4, c.IPv6} {
		seen := map[string]bool{}
		out := []string{}
		for _, s := range list {
			a, e := validDNSAddress(s)
			if e != nil {
				return c, e
			}
			if (i == 0) != a.Is4() {
				return c, fmt.Errorf("put IPv4 and IPv6 servers in their matching fields")
			}
			if !seen[a.String()] {
				seen[a.String()] = true
				out = append(out, a.String())
			}
		}
		if i == 0 {
			c.IPv4 = out
		} else {
			c.IPv6 = out
		}
	}
	return c, nil
}

type DNSTest struct {
	Server       string `json:"server"`
	OK           bool   `json:"ok"`
	Milliseconds int64  `json:"milliseconds"`
	Error        string `json:"error,omitempty"`
}

func testDNS(c DNSConfig) []DNSTest {
	result := []DNSTest{}
	for _, s := range append(append([]string{}, c.IPv4...), c.IPv6...) {
		start := time.Now()
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		r := net.Resolver{PreferGo: true, Dial: func(ctx context.Context, network, address string) (net.Conn, error) {
			return (&net.Dialer{Timeout: 2 * time.Second}).DialContext(ctx, network, net.JoinHostPort(s, "53"))
		}}
		answers, e := r.LookupHost(ctx, "example.com")
		cancel()
		v := DNSTest{Server: s, OK: e == nil && len(answers) > 0, Milliseconds: time.Since(start).Milliseconds()}
		if !v.OK {
			v.Error = "No DNS answer before timeout"
		}
		result = append(result, v)
	}
	return result
}
