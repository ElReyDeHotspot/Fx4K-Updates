package main

import (
	"context"
	"encoding/binary"
	"io"
	"net"
	"os/exec"
	"strings"
	"time"
)

func dnsName(data []byte, at int) (string, int, bool) {
	parts := []string{}
	end := 0
	visited := map[int]bool{}
	for depth := 0; depth < 64; depth++ {
		if at >= len(data) || visited[at] {
			return "", 0, false
		}
		visited[at] = true
		n := int(data[at])
		if n == 0 {
			if end == 0 {
				end = at + 1
			}
			return strings.ToLower(strings.Join(parts, ".")), end, len(parts) > 0
		}
		if n&192 == 192 {
			if at+1 >= len(data) {
				return "", 0, false
			}
			if end == 0 {
				end = at + 2
			}
			at = ((n & 63) << 8) | int(data[at+1])
			continue
		}
		if n > 63 || at+1+n > len(data) {
			return "", 0, false
		}
		part := string(data[at+1 : at+1+n])
		for _, c := range part {
			if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
				return "", 0, false
			}
		}
		parts = append(parts, part)
		at += n + 1
	}
	return "", 0, false
}
func dnsAnswers(data []byte) (string, map[string]int64) {
	answers := map[string]int64{}
	if len(data) < 12 || data[2]&128 == 0 || binary.BigEndian.Uint16(data[4:6]) != 1 {
		return "", answers
	}
	domain, at, ok := dnsName(data, 12)
	if !ok || at+4 > len(data) {
		return "", answers
	}
	at += 4
	count := int(binary.BigEndian.Uint16(data[6:8]))
	for i := 0; i < count && i < 64; i++ {
		_, next, ok := dnsName(data, at)
		if !ok || next+10 > len(data) {
			break
		}
		typ := binary.BigEndian.Uint16(data[next:])
		ttl := int64(binary.BigEndian.Uint32(data[next+4:]))
		n := int(binary.BigEndian.Uint16(data[next+8:]))
		at = next + 10
		if at+n > len(data) {
			break
		}
		if ttl > 3600 {
			ttl = 3600
		}
		if ttl < 1 {
			ttl = 1
		}
		if typ == 1 && n == 4 || typ == 28 && n == 16 {
			answers[net.IP(data[at:at+n]).String()] = ttl
		}
		at += n
	}
	return domain, answers
}
func decodeDNS(frame []byte) (string, []byte) {
	if len(frame) < 14 {
		return "", nil
	}
	typ := binary.BigEndian.Uint16(frame[12:14])
	at := 14
	if typ == 0x8100 || typ == 0x88a8 {
		if len(frame) < 18 {
			return "", nil
		}
		typ = binary.BigEndian.Uint16(frame[16:18])
		at = 18
	}
	var client string
	if typ == 0x0800 {
		if len(frame) < at+20 || frame[at+9] != 17 || frame[at]&15 < 5 {
			return "", nil
		}
		client = net.IP(frame[at+16 : at+20]).String()
		at += int(frame[at]&15) * 4
	} else if typ == 0x86dd {
		if len(frame) < at+40 || frame[at+6] != 17 {
			return "", nil
		}
		client = net.IP(frame[at+24 : at+40]).String()
		at += 40
	} else {
		return "", nil
	}
	if len(frame) < at+8 || binary.BigEndian.Uint16(frame[at:]) != 53 {
		return "", nil
	}
	return client, frame[at+8:]
}
func (e *engine) dnsCapture(ctx context.Context) {
	cmd := exec.CommandContext(ctx, "tcpdump", "-p", "-n", "-i", "br-lan", "-s", "1024", "-U", "-w", "-", "udp port 53")
	out, err := cmd.StdoutPipe()
	if err != nil || cmd.Start() != nil {
		return
	}
	defer cmd.Wait()
	header := make([]byte, 24)
	if _, err = io.ReadFull(out, header); err != nil {
		return
	}
	var order binary.ByteOrder = binary.LittleEndian
	magic := binary.LittleEndian.Uint32(header)
	if magic == 0xd4c3b2a1 || magic == 0x4d3cb2a1 {
		order = binary.BigEndian
	} else if magic != 0xa1b2c3d4 && magic != 0xa1b23c4d {
		return
	}
	if order.Uint32(header[20:24]) != 1 {
		return
	}
	e.Lock()
	e.DNSOK = true
	e.Unlock()
	defer func() { e.Lock(); e.DNSOK = false; e.Unlock() }()
	for {
		h := make([]byte, 16)
		if _, err = io.ReadFull(out, h); err != nil {
			return
		}
		n := order.Uint32(h[8:12])
		if n > 65536 {
			return
		}
		packet := make([]byte, int(n))
		if _, err = io.ReadFull(out, packet); err != nil {
			return
		}
		client, data := decodeDNS(packet)
		if data == nil {
			continue
		}
		e.Lock()
		e.DNSPackets++
		e.Unlock()
		domain, answers := dnsAnswers(data)
		if domain == "" {
			continue
		}
		e.Lock()
		e.DNSAnswers += uint64(len(answers))
		e.Unlock()
		now := time.Now().Unix()
		e.Lock()
		for ip, ttl := range answers {
			key := client + "|" + ip
			items := e.DNS[key]
			exists := false
			for i := range items {
				if items[i].Domain == domain {
					items[i].Expires = now + ttl
					exists = true
				}
			}
			if !exists && len(items) < 8 {
				items = append(items, dnsEntry{domain, now + ttl})
			}
			if len(e.DNS) < 8192 {
				e.DNS[key] = items
			}
		}
		e.Unlock()
	}
}
