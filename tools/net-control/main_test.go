package main

import (
	"encoding/json"
	"strings"
	"testing"
)

func testProfile() Profile {
	k, p := newKey()
	_, peer := newKey()
	return Profile{Name: "Test", Role: "client", PrivateKey: k, Addresses: []string{"10.77.0.2/32", "fd42:77::2/128"}, MTU: 1280, Peers: []Peer{{PublicKey: peer, AllowedIPs: []string{"0.0.0.0/0", "::/0"}, Endpoint: "vpn.example.com:51820"}}, PublicEndpoint: p}
}
func TestDNSPresetsAndManual(t *testing.T) {
	for _, p := range dnsPresets {
		c, e := validateDNS(DNSConfig{Mode: p.ID})
		if e != nil || len(c.IPv4) != 2 || len(c.IPv6) != 2 {
			t.Fatal(p.ID, e)
		}
	}
	c, e := validateDNS(DNSConfig{Mode: "manual", IPv4: []string{"9.9.9.9", "9.9.9.9"}, IPv6: []string{"2001:4860:4860:0:0:0:0:8888"}})
	if e != nil || len(c.IPv4) != 1 || c.IPv6[0] != "2001:4860:4860::8888" {
		t.Fatal(c, e)
	}
}
func TestDNSRejectsLoopsAndInjectedAddresses(t *testing.T) {
	for _, s := range []string{"127.0.0.1", "0.0.0.0", "224.0.0.1", "1.1.1.1#53", "1.1.1.1\nserver=bad", "example.com"} {
		if _, e := validateDNS(DNSConfig{Mode: "manual", IPv4: []string{s}}); e == nil {
			t.Fatal(s)
		}
	}
	if _, e := validateDNS(DNSConfig{Mode: "manual", IPv6: []string{"8.8.8.8"}}); e == nil {
		t.Fatal("wrong address family accepted")
	}
}
func TestCarrierResetsOverrides(t *testing.T) {
	v, e := validateDNS(DNSConfig{Mode: "carrier", Redirect: true, IPv4: []string{"8.8.8.8"}})
	if e != nil || v.Redirect || len(v.IPv4) != 0 || len(v.IPv6) != 0 {
		t.Fatal(v, e)
	}
}
func TestProfileRoundTripAndSecretProjection(t *testing.T) {
	p := testProfile()
	p.PublicEndpoint = ""
	v, e := validateProfile(p)
	if e != nil {
		t.Fatal(e)
	}
	v2, e := importProfile(ImportRequest{Name: "Imported", Role: "client", Config: quickConfig(v)})
	if e != nil || v2.PrivateKey != p.PrivateKey || len(v2.Peers[0].AllowedIPs) != 2 {
		t.Fatal(e)
	}
	b, _ := json.Marshal(publicProfile(v))
	if strings.Contains(string(b), v.PrivateKey) {
		t.Fatal("private key leaked")
	}
}
func TestHooksAndInterfaceCommandsAreRejected(t *testing.T) {
	p := testProfile()
	p.PublicEndpoint = ""
	s := quickConfig(p)
	for _, extra := range []string{"PostUp = touch /tmp/injected", "PreDown = anything", "Table = main", "FwMark = 7", "SaveConfig = true"} {
		r := strings.Replace(s, "[Interface]", "[Interface]\n"+extra, 1)
		if _, e := importProfile(ImportRequest{Name: "Test", Role: "client", Config: r}); e == nil {
			t.Fatal(extra)
		}
	}
}
func TestEndpointValidation(t *testing.T) {
	for _, s := range []string{"vpn.example.com:51820", "[2001:db8::1]:443", "192.0.2.1:123"} {
		if !endpoint(s) {
			t.Fatal(s)
		}
	}
	for _, s := range []string{"example.com;touch:44", "example.com:0", "[::]:443", "vpn.example.com:99999", "vpn.example.com:1\nPrivateKey=bad"} {
		if endpoint(s) {
			t.Fatal(s)
		}
	}
}
func TestServerPeerGenerationAndExport(t *testing.T) {
	k, _ := newKey()
	p := Profile{Name: "Server", Role: "server", PrivateKey: k, Addresses: []string{"10.77.0.1/24", "fd42:77::1/64"}, MTU: 1280, ListenPort: 51820, PublicEndpoint: "vpn.example.com:51820", AllowInternet: true}
	p, e := addPeer(PeerRequest{Profile: p, Name: "Phone"})
	if e != nil {
		t.Fatal(e)
	}
	p, e = addPeer(PeerRequest{Profile: p, Name: "Laptop"})
	if e != nil {
		t.Fatal(e)
	}
	if p.Peers[0].AllowedIPs[0] != "10.77.0.2/32" || p.Peers[1].AllowedIPs[0] != "10.77.0.3/32" {
		t.Fatal("address collision")
	}
	conf, e := exportPeer(PeerExportRequest{Profile: p, PublicKey: p.Peers[0].PublicKey})
	if e != nil || !strings.Contains(conf, "0.0.0.0/0, ::/0") || strings.Contains(conf, p.PrivateKey) {
		t.Fatal("invalid client export", e)
	}
	b, _ := json.Marshal(publicProfile(p))
	if strings.Contains(string(b), p.Peers[0].ClientPrivateKey) {
		t.Fatal("client key leaked")
	}
}
func TestDuplicatePeerRoutesRefused(t *testing.T) {
	p := testProfile()
	p.PublicEndpoint = ""
	_, key := newKey()
	p.Peers = append(p.Peers, Peer{PublicKey: key, AllowedIPs: []string{"0.0.0.0/0"}})
	if _, e := validateProfile(p); e == nil {
		t.Fatal("duplicate route owner")
	}
}
func TestClientNeedsPeerAndServerNeedsPort(t *testing.T) {
	p := testProfile()
	p.PublicEndpoint = ""
	p.Peers = nil
	if _, e := validateProfile(p); e == nil {
		t.Fatal("empty client")
	}
	p.Role = "server"
	if _, e := validateProfile(p); e == nil {
		t.Fatal("server without listen port")
	}
}
