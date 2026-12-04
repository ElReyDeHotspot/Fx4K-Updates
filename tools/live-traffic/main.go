// Local RAM-only traffic accounting. No packet contents or PCAP files are saved.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

type Count struct {
	Download uint64 `json:"download"`
	Upload   uint64 `json:"upload"`
}
type Client struct {
	IP   string `json:"ip"`
	MAC  string `json:"mac"`
	Name string `json:"name"`
}
type Row struct {
	LastSeen       int64  `json:"last_seen"`
	Key            string `json:"key"`
	Name           string `json:"name"`
	MAC            string `json:"mac,omitempty"`
	IP             string `json:"ip,omitempty"`
	Domain         string `json:"domain,omitempty"`
	Identification string `json:"identification,omitempty"`
	Protocol       string `json:"protocol,omitempty"`
	Count
}
type bucket struct {
	Minute int64
	WAN    Count
	Rows   map[string]Count
}
type Flow struct {
	Key, IP, Remote, Proto string
	Up, Down               uint64
}
type seen struct {
	Up, Down uint64
	At       int64
}
type dnsEntry struct {
	Domain  string
	Expires int64
}
type Sample struct {
	Time         int64   `json:"time"`
	DownloadMbps float64 `json:"download_mbps"`
	UploadMbps   float64 `json:"upload_mbps"`
}
type engine struct {
	LAN []*net.IPNet

	DNSPackets uint64
	DNSAnswers uint64

	sync.Mutex
	Started    int64
	Seen       map[string]seen
	DNS        map[string][]dnsEntry
	Clients    map[string]Client
	Rows       map[string]Row
	Buckets    [60]bucket
	WAN        Count
	Samples    []Sample
	LastWAN    Count
	HaveWAN    bool
	Baseline   bool
	DNSOK      bool
	EventsOK   bool
	LostEvents bool
	Acct       bool
}

func newEngine() *engine {
	return &engine{Started: time.Now().Unix(), Seen: map[string]seen{}, DNS: map[string][]dnsEntry{}, Clients: map[string]Client{}, Rows: map[string]Row{}}
}
func parseFlow(s string) (Flow, bool) {
	fields := strings.Fields(s)
	groups := []map[string]string{{}, {}}
	side := 0
	srcs := 0
	proto := ""
	for _, x := range fields {
		if x == "tcp" || x == "udp" || x == "icmp" || x == "icmpv6" || x == "gre" || x == "sctp" || x == "esp" || x == "ah" {
			proto = x
		}
		k, v, ok := strings.Cut(x, "=")
		if !ok {
			continue
		}
		if k == "src" {
			srcs++
			if srcs == 2 {
				side = 1
			}
		}
		if k == "src" || k == "dst" || k == "sport" || k == "dport" || k == "bytes" || k == "id" {
			groups[side][k] = v
		}
	}
	a, b := groups[0], groups[1]
	if srcs < 2 || net.ParseIP(a["src"]) == nil || net.ParseIP(a["dst"]) == nil {
		return Flow{}, false
	}
	up, e := strconv.ParseUint(a["bytes"], 10, 64)
	if e != nil {
		return Flow{}, false
	}
	down, e := strconv.ParseUint(b["bytes"], 10, 64)
	if e != nil {
		return Flow{}, false
	}
	return Flow{Key: strings.Join([]string{proto, a["src"], a["dst"], a["sport"], a["dport"], a["id"]}, "|"), IP: a["src"], Remote: a["dst"], Proto: proto, Up: up, Down: down}, true
}
func (e *engine) domain(ip, remote string, now int64) (string, string) {
	items := e.DNS[ip+"|"+remote]
	domains := map[string]bool{}
	for _, v := range items {
		if v.Expires > now {
			domains[v.Domain] = true
		}
	}
	if len(domains) == 1 {
		for d := range domains {
			return d, "DNS matched"
		}
	}
	if len(domains) > 1 {
		return "", "Shared destination"
	}
	return "", "Unclassified"
}
func app(domain string) string {
	for name, domains := range map[string][]string{"YouTube": {"youtube.com", "googlevideo.com", "ytimg.com", "youtu.be"}, "Netflix": {"netflix.com", "nflxvideo.net", "nflximg.net"}, "Google": {"google.com", "googleapis.com", "gstatic.com"}, "Microsoft": {"microsoft.com", "windowsupdate.com", "office.com", "live.com"}, "Apple": {"apple.com", "icloud.com"}, "Cloudflare": {"cloudflare.com"}, "GitHub": {"github.com", "githubusercontent.com"}, "Facebook": {"facebook.com", "fbcdn.net"}, "Instagram": {"instagram.com", "cdninstagram.com"}, "TikTok": {"tiktok.com", "tiktokcdn.com"}, "Spotify": {"spotify.com", "scdn.co"}, "Discord": {"discord.com", "discordapp.com"}, "OpenAI": {"openai.com", "chatgpt.com"}} {
		for _, d := range domains {
			if domain == d || strings.HasSuffix(domain, "."+d) {
				return name
			}
		}
	}
	return domain
}
func (e *engine) add(f Flow, now int64, baseline bool) {
	remote := net.ParseIP(f.Remote)
	if remote == nil || !remote.IsGlobalUnicast() || remote.IsPrivate() {
		return
	}
	for _, prefix := range e.LAN {
		if prefix.Contains(remote) {
			return
		}
	}
	if v := remote.To4(); v != nil && v[0] == 100 && v[1] >= 64 && v[1] <= 127 {
		return
	}
	client, ok := e.Clients[f.IP]
	if !ok {
		return
	}
	prior, exists := e.Seen[f.Key]
	e.Seen[f.Key] = seen{f.Up, f.Down, now}
	if baseline {
		return
	}
	var up, down uint64
	if exists {
		if f.Up >= prior.Up {
			up = f.Up - prior.Up
		}
		if f.Down >= prior.Down {
			down = f.Down - prior.Down
		}
	} else {
		up = f.Up
		down = f.Down
	}
	if up+down == 0 {
		return
	}
	domain, quality := e.domain(f.IP, f.Remote, now)
	dest := domain
	if dest == "" {
		dest = f.Remote
	}
	id := client.MAC
	if id == "" {
		id = f.IP
	}
	deviceKey := "device|" + id
	flowKey := "flow|" + id + "|" + dest + "|" + f.Proto
	application := app(domain)
	if application == "" {
		application = "Encrypted / unknown"
	}
	appKey := "app|" + application
	rows := []Row{{Key: deviceKey, Name: client.Name, MAC: client.MAC, IP: f.IP}, {Key: appKey, Name: application, Identification: quality}, {Key: flowKey, Name: client.Name, MAC: client.MAC, IP: f.IP, Domain: dest, Identification: quality, Protocol: strings.ToUpper(f.Proto)}}
	b := e.getBucket(now)
	for _, row := range rows {
		old, ok := e.Rows[row.Key]
		if !ok {
			if len(e.Rows) >= 2048 {
				e.LostEvents = true
				continue
			}
			old = row
		}
		old.LastSeen = now
		old.Download += down
		old.Upload += up
		e.Rows[row.Key] = old
		c := b.Rows[row.Key]
		c.Download += down
		c.Upload += up
		b.Rows[row.Key] = c
	}
}
func (e *engine) getBucket(now int64) *bucket {
	minute := now / 60
	i := int(minute % 60)
	if e.Buckets[i].Minute != minute {
		e.Buckets[i] = bucket{Minute: minute, Rows: map[string]Count{}}
	}
	return &e.Buckets[i]
}
func (e *engine) snapshot(proc string, now int64) {
	e.Lock()
	defer e.Unlock()
	file, err := os.Open(proc)
	if err != nil {
		e.Acct = false
		return
	}
	defer file.Close()
	e.Acct = true
	scan := bufio.NewScanner(file)
	scan.Buffer(make([]byte, 4096), 65536)
	for scan.Scan() {
		f, ok := parseFlow(scan.Text())
		if ok {
			e.Acct = true
			e.add(f, now, !e.Baseline)
		}
	}
	e.Baseline = true
	if scan.Err() != nil {
		e.LostEvents = true
	}
	for key, v := range e.Seen {
		if now-v.At > 3600 {
			delete(e.Seen, key)
		}
	}
	if len(e.Seen) > 16384 {
		e.Seen = map[string]seen{}
		e.Baseline = false
		e.LostEvents = true
	}
	for key, items := range e.DNS {
		out := items[:0]
		for _, v := range items {
			if v.Expires > now {
				out = append(out, v)
			}
		}
		if len(out) == 0 {
			delete(e.DNS, key)
		} else {
			e.DNS[key] = out
		}
	}
}
func (e *engine) readClients() {
	clients := map[string]Client{}
	for _, file := range []string{"/tmp/dhcp.leases", "/tmp/dnsmasq.leases"} {
		raw, _ := os.ReadFile(file)
		for _, line := range strings.Split(string(raw), "\n") {
			f := strings.Fields(line)
			if len(f) >= 4 && net.ParseIP(f[2]) != nil {
				clients[f[2]] = Client{f[2], strings.ToLower(f[1]), f[3]}
			}
		}
	}
	raw, err := exec.Command("ip", "-j", "neigh", "show", "dev", "br-lan").Output()
	if err == nil {
		var values []struct {
			Dst string `json:"dst"`
			MAC string `json:"lladdr"`
		}
		if json.Unmarshal(raw, &values) == nil {
			for _, v := range values {
				if v.MAC != "" {
					c := clients[v.Dst]
					c.IP = v.Dst
					c.MAC = strings.ToLower(v.MAC)
					if c.Name == "" || c.Name == "*" {
						c.Name = v.Dst
					}
					clients[v.Dst] = c
				}
			}
		}
	}
	e.Lock()
	e.Clients = clients
	e.LAN = nil
	if iface, err := net.InterfaceByName("br-lan"); err == nil {
		addresses, _ := iface.Addrs()
		for _, address := range addresses {
			_, prefix, err := net.ParseCIDR(address.String())
			if err == nil {
				e.LAN = append(e.LAN, prefix)
			}
		}
	}
	e.Unlock()
}
func readWAN() Count {
	dirs, _ := os.ReadDir("/sys/class/net")
	var c Count
	for _, d := range dirs {
		if !(strings.HasPrefix(d.Name(), "rmnet_data") || d.Name() == "qmwan0") {
			continue
		}
		read := func(name string) uint64 {
			b, _ := os.ReadFile("/sys/class/net/" + d.Name() + "/statistics/" + name)
			v, _ := strconv.ParseUint(strings.TrimSpace(string(b)), 10, 64)
			return v
		}
		c.Download += read("rx_bytes")
		c.Upload += read("tx_bytes")
	}
	return c
}
func (e *engine) wan(now int64) {
	current := readWAN()
	e.Lock()
	defer e.Unlock()
	if e.HaveWAN {
		var delta Count
		if current.Download >= e.LastWAN.Download {
			delta.Download = current.Download - e.LastWAN.Download
		}
		if current.Upload >= e.LastWAN.Upload {
			delta.Upload = current.Upload - e.LastWAN.Upload
		}
		e.WAN.Download += delta.Download
		e.WAN.Upload += delta.Upload
		b := e.getBucket(now)
		b.WAN.Download += delta.Download
		b.WAN.Upload += delta.Upload
		e.Samples = append(e.Samples, Sample{now, float64(delta.Download) * 8 / 2e6, float64(delta.Upload) * 8 / 2e6})
		if len(e.Samples) > 150 {
			e.Samples = e.Samples[len(e.Samples)-150:]
		}
	}
	e.LastWAN = current
	e.HaveWAN = true
}
func (e *engine) write(output string, now int64) {
	e.Lock()
	defer e.Unlock()
	rows := []Row{}
	hourRows := []Row{}
	h := map[string]Count{}
	var hour Count
	for _, b := range e.Buckets {
		if b.Minute < now/60-59 {
			continue
		}
		hour.Download += b.WAN.Download
		hour.Upload += b.WAN.Upload
		for key, v := range b.Rows {
			c := h[key]
			c.Download += v.Download
			c.Upload += v.Upload
			h[key] = c
		}
	}
	for key, v := range e.Rows {
		rows = append(rows, v)
		if c, ok := h[key]; ok {
			r := v
			r.Count = c
			hourRows = append(hourRows, r)
		}
	}
	trim := func(values []Row) []Row {
		sort.Slice(values, func(i, j int) bool { return values[i].LastSeen > values[j].LastSeen })
		result := []Row{}
		flows := 0
		for _, row := range values {
			if strings.HasPrefix(row.Key, "flow|") {
				flows++
				if flows > 100 {
					continue
				}
			}
			result = append(result, row)
		}
		return result
	}
	rows = trim(rows)
	hourRows = trim(hourRows)
	clients := []Client{}
	for _, v := range e.Clients {
		clients = append(clients, v)
	}
	data := map[string]any{"schema": 1, "started_at": e.Started, "updated_at": now, "wan": e.WAN, "hour_wan": hour, "rows": rows, "hour_rows": hourRows, "clients": clients, "samples": e.Samples, "dns_observer": e.DNSOK, "dns_packets": e.DNSPackets, "dns_answers": e.DNSAnswers, "dns_mappings": len(e.DNS), "destroy_events": e.EventsOK, "coverage_partial": e.LostEvents || !e.EventsOK || accelerationPresent(), "accounting": e.Acct, "note": "Device and application totals use observed kernel flow counters and may lag hardware acceleration. WAN totals use interface counters and include router traffic and transport overhead. DNS attribution does not reveal HTTPS contents."}
	raw, err := json.Marshal(data)
	if err == nil {
		tmp, err := os.CreateTemp(filepath.Dir(output), ".live-traffic-")
		if err == nil {
			tmp.Chmod(0600)
			_, err = tmp.Write(raw)
			tmp.Close()
			if err == nil {
				err = os.Rename(tmp.Name(), output)
			}
			if err != nil {
				os.Remove(tmp.Name())
			}
		}
	}
}
func (e *engine) events(ctx context.Context) {
	cmd := exec.CommandContext(ctx, "conntrack", "-E", "-e", "DESTROY", "-o", "extended")
	out, err := cmd.StdoutPipe()
	if err != nil {
		return
	}
	if cmd.Start() != nil {
		return
	}
	e.Lock()
	e.EventsOK = true
	e.Unlock()
	scan := bufio.NewScanner(out)
	scan.Buffer(make([]byte, 4096), 65536)
	for scan.Scan() {
		f, ok := parseFlow(scan.Text())
		if ok {
			e.Lock()
			e.add(f, time.Now().Unix(), !e.Baseline)
			delete(e.Seen, f.Key)
			e.Unlock()
		}
	}
	cmd.Wait()
	e.Lock()
	e.EventsOK = false
	if ctx.Err() == nil {
		e.LostEvents = true
	}
	e.Unlock()
}
func main() {
	output := flag.String("output", "", "RAM status file")
	proc := flag.String("conntrack", "/proc/net/nf_conntrack", "Kernel flow source")
	flag.Parse()
	if *output == "" {
		os.Exit(2)
	}
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer cancel()
	e := newEngine()
	e.readClients()
	e.snapshot(*proc, e.Started)
	e.wan(e.Started)
	var children sync.WaitGroup
	children.Add(2)
	go func() { defer children.Done(); e.events(ctx) }()
	go func() { defer children.Done(); e.dnsCapture(ctx) }()
	clear := make(chan os.Signal, 1)
	signal.Notify(clear, syscall.SIGUSR1)
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	n := 0
	for {
		select {
		case <-ctx.Done():
			children.Wait()
			return
		case <-clear:
			e.Lock()
			fresh := newEngine()
			e.Started = fresh.Started
			e.Seen = fresh.Seen
			e.DNS = fresh.DNS
			e.Rows = fresh.Rows
			e.Buckets = fresh.Buckets
			e.WAN = Count{}
			e.HaveWAN = false
			e.Samples = nil
			e.Baseline = false
			e.LostEvents = false
			e.Unlock()
		case t := <-ticker.C:
			n++
			if n%5 == 1 {
				e.readClients()
			}
			now := t.Unix()
			e.snapshot(*proc, now)
			e.wan(now)
			e.write(*output, now)
		}
	}
}

func accelerationPresent() bool { _, err := os.Stat("/sys/module/ecmipam"); return err == nil }
