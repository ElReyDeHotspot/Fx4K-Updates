package main

import (
	"encoding/binary"
	"net"
	"os"
	"path/filepath"
	"testing"
)

func TestFlowParsing(t *testing.T) {
	f, ok := parseFlow("ipv4 2 tcp 6 40 ESTABLISHED src=192.0.2.2 dst=198.51.100.1 sport=1234 dport=443 packets=2 bytes=240 src=198.51.100.1 dst=192.0.2.2 sport=443 dport=1234 packets=3 bytes=960 mark=1")
	if !ok || f.Up != 240 || f.Down != 960 || f.IP != "192.0.2.2" {
		t.Fatal(f, ok)
	}
	if _, ok = parseFlow("src=bad dst=x"); ok {
		t.Fatal("malformed accepted")
	}
}
func TestBaselineAndDeltas(t *testing.T) {
	e := newEngine()
	e.Clients["192.0.2.2"] = Client{"192.0.2.2", "02:00:00:00:00:02", "Test"}
	f := Flow{Key: "test", IP: "192.0.2.2", Remote: "198.51.100.1", Proto: "tcp", Up: 100, Down: 200}
	e.add(f, 100, true)
	f.Up = 130
	f.Down = 260
	e.add(f, 102, false)
	c := e.Rows["device|02:00:00:00:00:02"]
	if c.Upload != 30 || c.Download != 60 {
		t.Fatal(c)
	}
	e.add(f, 104, false)
	if e.Rows[c.Key].Download != 60 {
		t.Fatal("double counted")
	}
	f.Up = 1
	f.Down = 2
	e.add(f, 106, false)
	if e.Rows[c.Key].Download != 60 {
		t.Fatal("reset wrapped")
	}
}
func TestDNSAttributionAndSharedHosts(t *testing.T) {
	e := newEngine()
	e.DNS["192.0.2.2|198.51.100.1"] = []dnsEntry{{"youtube.com", 200}}
	d, q := e.domain("192.0.2.2", "198.51.100.1", 100)
	if d != "youtube.com" || q != "DNS matched" || app(d) != "YouTube" {
		t.Fatal(d, q)
	}
	e.DNS["192.0.2.2|198.51.100.1"] = append(e.DNS["192.0.2.2|198.51.100.1"], dnsEntry{"other.example", 200})
	d, q = e.domain("192.0.2.2", "198.51.100.1", 100)
	if d != "" || q != "Shared destination" {
		t.Fatal("ambiguous attribution", d, q)
	}
}
func TestDNSDecoderAndPointerBounds(t *testing.T) {
	data := []byte{0, 1, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0, 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'c', 'o', 'm', 0, 0, 1, 0, 1, 0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 192, 0, 2, 20}
	name, answers := dnsAnswers(data)
	if name != "example.com" || answers["192.0.2.20"] != 60 {
		t.Fatal(name, answers)
	}
	if _, _, ok := dnsName([]byte{0xc0, 0}, 0); ok {
		t.Fatal("pointer loop accepted")
	}
	frame := make([]byte, 14+20+8)
	binary.BigEndian.PutUint16(frame[12:], 0x0800)
	frame[14] = 0x45
	frame[23] = 17
	copy(frame[30:], []byte{192, 0, 2, 2})
	binary.BigEndian.PutUint16(frame[34:], 53)
	frame = append(frame, data...)
	client, payload := decodeDNS(frame)
	if client != "192.0.2.2" || len(payload) != len(data) {
		t.Fatal(client, len(payload))
	}
}
func TestHourBucketAndAtomicOutput(t *testing.T) {
	e := newEngine()
	e.Clients["192.0.2.2"] = Client{"192.0.2.2", "", "Test"}
	e.add(Flow{Key: "x", IP: "192.0.2.2", Remote: "198.51.100.1", Up: 20, Down: 40}, 120, false)
	file := filepath.Join(t.TempDir(), "status.json")
	e.write(file, 120)
	data, err := os.ReadFile(file)
	if err != nil || len(data) == 0 {
		t.Fatal(err)
	}
	e.getBucket(3720)
	if e.Buckets[2].Minute != 62 {
		t.Fatal("old bucket retained")
	}
}

func TestICMPFlowsHaveDistinctIDs(t *testing.T) {
	a, ok := parseFlow("ipv4 2 icmp 1 20 src=192.0.2.2 dst=198.51.100.1 type=8 code=0 id=1 packets=1 bytes=84 src=198.51.100.1 dst=192.0.2.2 type=0 code=0 id=1 packets=1 bytes=84")
	b, other := parseFlow("ipv4 2 icmp 1 20 src=192.0.2.2 dst=198.51.100.1 type=8 code=0 id=2 packets=1 bytes=84 src=198.51.100.1 dst=192.0.2.2 type=0 code=0 id=2 packets=1 bytes=84")
	if !ok || !other || a.Key == b.Key {
		t.Fatal("ICMP connections were merged")
	}
}

func TestLocalIPv6ManagementIsNotInternetTraffic(t *testing.T) {
	e := newEngine()
	_, prefix, _ := net.ParseCIDR("2001:db8:1234::/64")
	e.LAN = []*net.IPNet{prefix}
	e.Clients["2001:db8:1234::2"] = Client{IP: "2001:db8:1234::2"}
	e.add(Flow{Key: "local", IP: "2001:db8:1234::2", Remote: "2001:db8:1234::1", Up: 100, Down: 200}, 100, false)
	if len(e.Rows) != 0 {
		t.Fatal("local management counted as Internet")
	}
}
