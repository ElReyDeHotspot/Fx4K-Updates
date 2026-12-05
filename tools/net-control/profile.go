package main

import (
	"bufio"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"unicode"
)

type Peer struct {
	Name             string   `json:"name"`
	PublicKey        string   `json:"public_key"`
	PresharedKey     string   `json:"preshared_key,omitempty"`
	AllowedIPs       []string `json:"allowed_ips"`
	Endpoint         string   `json:"endpoint,omitempty"`
	Keepalive        int      `json:"keepalive"`
	ClientPrivateKey string   `json:"client_private_key,omitempty"`
}
type Profile struct {
	Schema          int      `json:"schema"`
	Name            string   `json:"name"`
	Role            string   `json:"role"`
	PrivateKey      string   `json:"private_key"`
	Addresses       []string `json:"addresses"`
	DNS             []string `json:"dns"`
	MTU             int      `json:"mtu"`
	ListenPort      int      `json:"listen_port"`
	Peers           []Peer   `json:"peers"`
	Routing         string   `json:"routing"`
	UseDNS          bool     `json:"use_dns"`
	Boot            bool     `json:"boot"`
	KillSwitch      bool     `json:"kill_switch"`
	AllowLAN        bool     `json:"allow_lan"`
	AllowInternet   bool     `json:"allow_internet"`
	AllowManagement bool     `json:"allow_management"`
	PublicEndpoint  string   `json:"public_endpoint,omitempty"`
	ClientRoutes    []string `json:"client_routes"`
	Kind            string   `json:"kind"`
}
type ImportRequest struct {
	Name       string `json:"name"`
	Role       string `json:"role"`
	Config     string `json:"config"`
	Routing    string `json:"routing"`
	UseDNS     bool   `json:"use_dns"`
	Boot       bool   `json:"boot"`
	KillSwitch bool   `json:"kill_switch"`
}
type PeerRequest struct {
	Profile      Profile  `json:"profile"`
	Name         string   `json:"name"`
	PublicKey    string   `json:"public_key"`
	AllowedIPs   []string `json:"allowed_ips"`
	PresharedKey string   `json:"preshared_key"`
}
type PeerExportRequest struct {
	Profile   Profile `json:"profile"`
	PublicKey string  `json:"public_key"`
}
type MergeRequest struct {
	Profile Profile        `json:"profile"`
	Changes map[string]any `json:"changes"`
}

func mergeProfile(r MergeRequest) (Profile, error) {
	p := r.Profile
	for k, v := range r.Changes {
		switch k {
		case "name", "routing", "public_endpoint":
			s, ok := v.(string)
			if !ok {
				return p, fmt.Errorf("invalid text setting")
			}
			switch k {
			case "name":
				p.Name = s
			case "routing":
				p.Routing = s
			case "public_endpoint":
				p.PublicEndpoint = s
			}
		case "boot", "use_dns", "kill_switch", "allow_lan", "allow_internet", "allow_management":
			b, ok := v.(bool)
			if !ok {
				return p, fmt.Errorf("invalid switch setting")
			}
			switch k {
			case "boot":
				p.Boot = b
			case "use_dns":
				p.UseDNS = b
			case "kill_switch":
				p.KillSwitch = b
			case "allow_lan":
				p.AllowLAN = b
			case "allow_internet":
				p.AllowInternet = b
			case "allow_management":
				p.AllowManagement = b
			}
		case "mtu", "listen_port":
			n, ok := v.(float64)
			if !ok || n != float64(int(n)) {
				return p, fmt.Errorf("invalid numeric setting")
			}
			if k == "mtu" {
				p.MTU = int(n)
			} else {
				p.ListenPort = int(n)
			}
		case "addresses", "dns", "client_routes":
			a, ok := v.([]any)
			if !ok {
				return p, fmt.Errorf("invalid address list")
			}
			s := []string{}
			for _, item := range a {
				x, ok := item.(string)
				if !ok {
					return p, fmt.Errorf("invalid address")
				}
				s = append(s, x)
			}
			switch k {
			case "addresses":
				p.Addresses = s
			case "dns":
				p.DNS = s
			case "client_routes":
				p.ClientRoutes = s
			}
		default:
			return p, fmt.Errorf("unsupported profile setting")
		}
	}
	return validateProfile(p)
}
func label(s string) bool {
	return len(s) > 0 && len(s) <= 64 && !strings.ContainsFunc(s, func(r rune) bool { return unicode.IsControl(r) })
}
func key(s string) bool {
	b, e := base64.StdEncoding.Strict().DecodeString(s)
	if e != nil || len(b) != 32 {
		return false
	}
	for _, v := range b {
		if v != 0 {
			return true
		}
	}
	return false
}
func newKey() (string, string) {
	k, e := ecdh.X25519().GenerateKey(rand.Reader)
	if e != nil {
		return "", ""
	}
	return base64.StdEncoding.EncodeToString(k.Bytes()), base64.StdEncoding.EncodeToString(k.PublicKey().Bytes())
}
func publicKey(s string) string {
	b, e := base64.StdEncoding.DecodeString(s)
	if e != nil {
		return ""
	}
	k, e := ecdh.X25519().NewPrivateKey(b)
	if e != nil {
		return ""
	}
	return base64.StdEncoding.EncodeToString(k.PublicKey().Bytes())
}
func endpoint(s string) bool {
	host, port, e := net.SplitHostPort(s)
	n, ne := strconv.Atoi(port)
	if e != nil || ne != nil || n < 1 || n > 65535 || host == "" || len(host) > 253 {
		return false
	}
	if a, e := netip.ParseAddr(host); e == nil {
		return a.Zone() == "" && !a.IsUnspecified() && !a.IsMulticast()
	}
	for _, label := range strings.Split(host, ".") {
		if label == "" || len(label) > 63 || strings.HasPrefix(label, "-") || strings.HasSuffix(label, "-") {
			return false
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}
func prefixes(values []string, masked bool) ([]string, error) {
	if len(values) > 64 {
		return nil, fmt.Errorf("too many network prefixes")
	}
	out := []string{}
	seen := map[string]bool{}
	for _, s := range values {
		p, e := netip.ParsePrefix(strings.TrimSpace(s))
		if e != nil || p.Addr().Zone() != "" || p.Addr().IsMulticast() {
			return nil, fmt.Errorf("use IPv4/IPv6 addresses with CIDR prefix lengths")
		}
		if masked {
			p = p.Masked()
		} else if p.Addr().IsUnspecified() || p.Addr().IsLoopback() {
			return nil, fmt.Errorf("use a unicast tunnel address")
		}
		if !seen[p.String()] {
			out = append(out, p.String())
			seen[p.String()] = true
		}
	}
	return out, nil
}
func validateProfile(p Profile) (Profile, error) {
	p.Schema = 1
	if !label(p.Name) {
		return p, fmt.Errorf("provide a profile name up to 64 characters")
	}
	if p.Role != "client" && p.Role != "server" {
		return p, fmt.Errorf("choose client or server mode")
	}
	if !key(p.PrivateKey) {
		return p, fmt.Errorf("provide a valid WireGuard private key")
	}
	if p.MTU == 0 {
		p.MTU = 1280
	}
	if p.MTU < 1280 || p.MTU > 1500 {
		return p, fmt.Errorf("MTU must be between 1280 and 1500")
	}
	if p.ListenPort < 0 || p.ListenPort > 65535 || (p.Role == "server" && p.ListenPort == 0) {
		return p, fmt.Errorf("choose a valid listen port")
	}
	var e error
	p.Addresses, e = prefixes(p.Addresses, false)
	if e != nil {
		return p, e
	}
	if len(p.Addresses) == 0 || len(p.Addresses) > 8 {
		return p, fmt.Errorf("provide one to eight tunnel addresses")
	}
	if len(p.DNS) > 8 {
		return p, fmt.Errorf("too many DNS servers")
	}
	for i, s := range p.DNS {
		a, e := validDNSAddress(s)
		if e != nil {
			return p, e
		}
		p.DNS[i] = a.String()
	}
	if p.Routing == "" {
		p.Routing = "lan"
	}
	if p.Routing != "lan" && p.Routing != "router-lan" && p.Routing != "split" {
		return p, fmt.Errorf("choose LAN, router and LAN, or split routing")
	}
	if p.Kind == "" {
		p.Kind = "wireguard"
	}
	if p.Kind != "wireguard" && p.Kind != "warp" {
		return p, fmt.Errorf("invalid tunnel kind")
	}
	if len(p.Peers) > 32 || p.Role == "client" && len(p.Peers) == 0 {
		return p, fmt.Errorf("provide up to 32 peers; a client needs at least one")
	}
	seen := map[string]bool{}
	routes := map[string]string{}
	for i, v := range p.Peers {
		if v.Name == "" {
			v.Name = fmt.Sprintf("Peer %d", i+1)
		}
		if !label(v.Name) || !key(v.PublicKey) || seen[v.PublicKey] || v.PublicKey == publicKey(p.PrivateKey) {
			return p, fmt.Errorf("provide unique peer public keys and valid names")
		}
		seen[v.PublicKey] = true
		if v.PresharedKey != "" && !key(v.PresharedKey) {
			return p, fmt.Errorf("invalid preshared key")
		}
		if v.ClientPrivateKey != "" && (!key(v.ClientPrivateKey) || publicKey(v.ClientPrivateKey) != v.PublicKey) {
			return p, fmt.Errorf("generated peer key does not match")
		}
		v.AllowedIPs, e = prefixes(v.AllowedIPs, true)
		if e != nil {
			return p, e
		}
		if len(v.AllowedIPs) == 0 {
			return p, fmt.Errorf("each peer needs allowed IPs")
		}
		for _, route := range v.AllowedIPs {
			if owner := routes[route]; owner != "" && owner != v.PublicKey {
				return p, fmt.Errorf("two peers cannot own the same allowed prefix")
			}
			routes[route] = v.PublicKey
		}
		if v.Endpoint != "" && !endpoint(v.Endpoint) {
			return p, fmt.Errorf("use hostname:port or [IPv6]:port endpoints")
		}
		if v.Keepalive < 0 || v.Keepalive > 65535 {
			return p, fmt.Errorf("invalid keepalive interval")
		}
		p.Peers[i] = v
	}
	if p.Role == "client" && p.UseDNS {
		for _, s := range p.DNS {
			a, _ := netip.ParseAddr(s)
			family := false
			covered := false
			for _, address := range p.Addresses {
				prefix, _ := netip.ParsePrefix(address)
				if prefix.Addr().Is4() == a.Is4() {
					family = true
				}
			}
			for _, peer := range p.Peers {
				for _, route := range peer.AllowedIPs {
					prefix, _ := netip.ParsePrefix(route)
					if prefix.Contains(a) {
						covered = true
					}
				}
			}
			if !family || !covered {
				return p, fmt.Errorf("profile DNS needs a matching tunnel address family and a peer allowed network covering that DNS server")
			}
		}
	}
	if p.PublicEndpoint != "" && !endpoint(p.PublicEndpoint) {
		return p, fmt.Errorf("invalid public server endpoint")
	}
	p.ClientRoutes, e = prefixes(p.ClientRoutes, true)
	return p, e
}
func split(s string) []string {
	return strings.FieldsFunc(s, func(r rune) bool { return r == ',' || unicode.IsSpace(r) })
}
func importProfile(r ImportRequest) (Profile, error) {
	p := Profile{Name: r.Name, Role: r.Role, Routing: r.Routing, UseDNS: r.UseDNS, Boot: r.Boot, KillSwitch: r.KillSwitch, Kind: "wireguard"}
	if p.Role == "" {
		p.Role = "client"
	}
	if len(r.Config) > 49152 {
		return p, fmt.Errorf("configuration is too large")
	}
	scan := bufio.NewScanner(strings.NewReader(r.Config))
	section := ""
	seenInterface := false
	var peer *Peer
	for scan.Scan() {
		line := strings.TrimSpace(strings.SplitN(scan.Text(), "#", 2)[0])
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "[") {
			switch strings.ToLower(line) {
			case "[interface]":
				if seenInterface {
					return p, fmt.Errorf("only one interface is allowed")
				}
				seenInterface = true
				section = "interface"
			case "[peer]":
				p.Peers = append(p.Peers, Peer{})
				peer = &p.Peers[len(p.Peers)-1]
				section = "peer"
			default:
				return p, fmt.Errorf("unsupported configuration section")
			}
			continue
		}
		parts := strings.SplitN(line, "=", 2)
		if len(parts) != 2 {
			return p, fmt.Errorf("invalid configuration line")
		}
		k, v := strings.ToLower(strings.TrimSpace(parts[0])), strings.TrimSpace(parts[1])
		number := func() (int, error) { return strconv.Atoi(v) }
		var e error
		if section == "interface" {
			switch k {
			case "privatekey":
				p.PrivateKey = v
			case "address":
				p.Addresses = append(p.Addresses, split(v)...)
			case "dns":
				p.DNS = append(p.DNS, split(v)...)
			case "mtu":
				p.MTU, e = number()
			case "listenport":
				p.ListenPort, e = number()
			default:
				return p, fmt.Errorf("unsupported interface setting; shell hooks, custom tables and fwmarks are not imported")
			}
		} else if section == "peer" && peer != nil {
			switch k {
			case "publickey":
				peer.PublicKey = v
			case "presharedkey":
				peer.PresharedKey = v
			case "allowedips":
				peer.AllowedIPs = append(peer.AllowedIPs, split(v)...)
			case "endpoint":
				peer.Endpoint = v
			case "persistentkeepalive":
				peer.Keepalive, e = number()
			default:
				return p, fmt.Errorf("unsupported peer setting")
			}
		} else {
			return p, fmt.Errorf("settings must appear inside a section")
		}
		if e != nil {
			return p, fmt.Errorf("invalid numeric setting")
		}
	}
	if scan.Err() != nil {
		return p, fmt.Errorf("invalid configuration")
	}
	return validateProfile(p)
}
func wireguardConfig(p Profile) string {
	var s strings.Builder
	fmt.Fprintf(&s, "[Interface]\nPrivateKey = %s\nListenPort = %d\nFwMark = 5326080\n", p.PrivateKey, p.ListenPort)
	for _, v := range p.Peers {
		fmt.Fprintf(&s, "\n[Peer]\nPublicKey = %s\n", v.PublicKey)
		if v.PresharedKey != "" {
			fmt.Fprintf(&s, "PresharedKey = %s\n", v.PresharedKey)
		}
		fmt.Fprintf(&s, "AllowedIPs = %s\n", strings.Join(v.AllowedIPs, ", "))
		if v.Endpoint != "" {
			fmt.Fprintf(&s, "Endpoint = %s\n", v.Endpoint)
		}
		fmt.Fprintf(&s, "PersistentKeepalive = %d\n", v.Keepalive)
	}
	return s.String()
}
func quickConfig(p Profile) string {
	s := wireguardConfig(p)
	s = strings.Replace(s, "FwMark = 5326080\n", fmt.Sprintf("Address = %s\nMTU = %d\n", strings.Join(p.Addresses, ", "), p.MTU), 1)
	if len(p.DNS) > 0 {
		s = strings.Replace(s, "[Interface]\n", "[Interface]\nDNS = "+strings.Join(p.DNS, ", ")+"\n", 1)
	}
	return s
}
func publicProfile(p Profile) any {
	peers := []map[string]any{}
	for _, v := range p.Peers {
		peers = append(peers, map[string]any{"name": v.Name, "public_key": v.PublicKey, "allowed_ips": v.AllowedIPs, "endpoint": v.Endpoint, "keepalive": v.Keepalive, "has_preshared_key": v.PresharedKey != "", "can_export_client": v.ClientPrivateKey != ""})
	}
	return map[string]any{"schema": p.Schema, "name": p.Name, "role": p.Role, "public_key": publicKey(p.PrivateKey), "addresses": p.Addresses, "dns": p.DNS, "mtu": p.MTU, "listen_port": p.ListenPort, "peers": peers, "routing": p.Routing, "use_dns": p.UseDNS, "boot": p.Boot, "kill_switch": p.KillSwitch, "allow_lan": p.AllowLAN, "allow_internet": p.AllowInternet, "allow_management": p.AllowManagement, "public_endpoint": p.PublicEndpoint, "client_routes": p.ClientRoutes, "kind": p.Kind}
}
func addPeer(r PeerRequest) (Profile, error) {
	p, e := validateProfile(r.Profile)
	if e != nil {
		return p, e
	}
	if p.Role != "server" {
		return p, fmt.Errorf("add clients to a server profile")
	}
	v := Peer{Name: r.Name, PublicKey: r.PublicKey, PresharedKey: r.PresharedKey, AllowedIPs: r.AllowedIPs, Keepalive: 25}
	if v.PublicKey == "" {
		v.ClientPrivateKey, v.PublicKey = newKey()
	}
	if len(v.AllowedIPs) == 0 {
		for _, s := range p.Addresses {
			prefix, _ := netip.ParsePrefix(s)
			candidate := prefix.Masked().Addr().Next()
			for n := 0; n < 1024 && prefix.Contains(candidate); n++ {
				used := candidate == prefix.Addr()
				for _, peer := range p.Peers {
					for _, allowed := range peer.AllowedIPs {
						a, _ := netip.ParsePrefix(allowed)
						if a.Contains(candidate) {
							used = true
						}
					}
				}
				if !used {
					bits := 128
					if candidate.Is4() {
						bits = 32
					}
					v.AllowedIPs = append(v.AllowedIPs, netip.PrefixFrom(candidate, bits).String())
					break
				}
				candidate = candidate.Next()
			}
		}
	}
	p.Peers = append(p.Peers, v)
	return validateProfile(p)
}
func exportPeer(r PeerExportRequest) (string, error) {
	p, e := validateProfile(r.Profile)
	if e != nil {
		return "", e
	}
	if p.Role != "server" || p.PublicEndpoint == "" {
		return "", fmt.Errorf("set the server public endpoint before exporting a client")
	}
	for _, v := range p.Peers {
		if v.PublicKey == r.PublicKey {
			if v.ClientPrivateKey == "" {
				return "", fmt.Errorf("this peer uses its own private key")
			}
			routes := p.ClientRoutes
			if p.AllowInternet {
				routes = []string{}
				for _, a := range p.Addresses {
					prefix, _ := netip.ParsePrefix(a)
					if prefix.Addr().Is4() {
						routes = append(routes, "0.0.0.0/0")
					} else {
						routes = append(routes, "::/0")
					}
				}
			}
			if len(routes) == 0 {
				for _, a := range p.Addresses {
					x, _ := netip.ParsePrefix(a)
					routes = append(routes, x.Masked().String())
				}
			}
			client := Profile{PrivateKey: v.ClientPrivateKey, Addresses: v.AllowedIPs, DNS: p.DNS, MTU: p.MTU, Peers: []Peer{{PublicKey: publicKey(p.PrivateKey), PresharedKey: v.PresharedKey, AllowedIPs: routes, Endpoint: p.PublicEndpoint, Keepalive: 25}}}
			return quickConfig(client), nil
		}
	}
	return "", fmt.Errorf("peer not found")
}
