package main

import (
	"encoding/json"
	"fmt"
	"reflect"
	"strconv"
	"strings"
	"time"
	"unicode"
)

type WiFiNetwork struct {
	SSID           string `json:"ssid"`
	Security       int    `json:"security_type"`
	Password       string `json:"password,omitempty"`
	UpdatePassword bool   `json:"update_password"`
	Broadcast      bool   `json:"broadcast"`
	Isolation      bool   `json:"isolation"`
	Band24         bool   `json:"band24"`
	Band5          bool   `json:"band5"`
}
type WiFiAdvanced struct {
	Standard24 int `json:"wifi_2g_standard"`
	Channel24  int `json:"wifi_2g_channel"`
	Width24    int `json:"wifi_2g_bandwidth"`
	Standard5  int `json:"wifi_5g_standard"`
	Channel5   int `json:"wifi_5g_channel"`
	Width5     int `json:"wifi_5g_bandwidth"`
}
type WiFiConfig struct {
	Enabled  bool         `json:"enabled"`
	MLO      bool         `json:"mlo"`
	DFS      bool         `json:"dfs"`
	Primary  WiFiNetwork  `json:"primary"`
	Guest    WiFiNetwork  `json:"guest"`
	Advanced WiFiAdvanced `json:"advanced"`
}
type WiFiRequest struct {
	Revision string     `json:"revision"`
	Config   WiFiConfig `json:"config"`
}
type wifiSnapshot struct {
	Config                WiFiConfig
	Channels24, Channels5 []int
}

func channelList(v any) []int {
	out := []int{0}
	for _, s := range strings.Split(textValue(v), ",") {
		n, e := strconv.Atoi(strings.TrimSpace(s))
		if e == nil && n > 0 {
			out = append(out, n)
		}
	}
	return out
}
func readWiFi(b oemCaller) (wifiSnapshot, error) {
	var s wifiSnapshot
	c, e := b.Call("sysinterface.wifi", "get_wifi_ap_settings", nil)
	if e != nil {
		return s, e
	}
	s.Config.Enabled = number(c["enabled"]) == 1
	s.Config.MLO = number(c["mlo_enabled"]) == 1
	s.Config.DFS = number(c["dfs_enabled"]) == 1
	a, e := b.Call("sysinterface.wifi", "get_advanced_settings", nil)
	if e != nil {
		return s, e
	}
	raw, _ := json.Marshal(a)
	if e = json.Unmarshal(raw, &s.Config.Advanced); e != nil {
		return s, e
	}
	for _, entry := range []struct {
		name string
		p    *WiFiNetwork
	}{{"primary", &s.Config.Primary}, {"guest", &s.Config.Guest}} {
		obj := "sysinterface.wifi." + entry.name
		p, e := b.Call(obj, "get_profile", nil)
		if e != nil {
			return s, e
		}
		n := entry.p
		n.SSID = textValue(p["ssid"])
		n.Security = number(p["security_type"])
		n.Password = textValue(p["password"])
		n.Broadcast = number(p["broadcast_enabled"]) == 1
		n.Isolation = number(p["privacy_separation"]) == 1
		for _, band := range []int{1, 2} {
			v, e := b.Call(obj, "get_profile_enabled", map[string]any{"band": band})
			if e != nil {
				return s, e
			}
			if band == 1 {
				n.Band24 = number(v["enabled"]) == 1
			} else {
				n.Band5 = number(v["enabled"]) == 1
			}
		}
	}
	for _, which := range []string{"24", "5"} {
		v, e := b.Call("sysinterface.wifi", "get_wifi"+which+"_chlist", nil)
		if e != nil {
			return s, e
		}
		list := channelList(v["wifi"+which+"_channel_list"])
		if len(list) < 2 {
			return s, fmt.Errorf("OEM channel capabilities are unavailable")
		}
		if which == "24" {
			s.Channels24 = list
		} else {
			s.Channels5 = list
		}
	}
	return s, nil
}
func wifiPublic(s wifiSnapshot) map[string]any {
	c := s.Config
	c.Primary.Password = ""
	c.Guest.Password = ""
	out := map[string]any{"config": c, "has_password": map[string]bool{"primary": s.Config.Primary.Password != "", "guest": s.Config.Guest.Password != ""}, "channels24": s.Channels24, "channels5": s.Channels5, "mlo_supported": true}
	out["revision"] = revision(out)
	return out
}
func member(n int, values []int) bool {
	for _, v := range values {
		if n == v {
			return true
		}
	}
	return false
}
func validateWiFi(c WiFiConfig, s wifiSnapshot) (WiFiConfig, error) {
	for _, n := range []*WiFiNetwork{&c.Primary, &c.Guest} {
		if len(n.SSID) < 1 || len(n.SSID) > 32 || strings.ContainsFunc(n.SSID, unicode.IsControl) {
			return c, fmt.Errorf("Wi-Fi names must use 1-32 UTF-8 bytes without control characters")
		}
		if !member(n.Security, []int{0, 4, 6, 7}) {
			return c, fmt.Errorf("choose an OEM Wi-Fi security mode")
		}
		if n.UpdatePassword && n.Security != 0 {
			if len(n.Password) < 8 || len(n.Password) > 63 || strings.ContainsFunc(n.Password, func(r rune) bool { return r < 32 || r > 126 }) {
				return c, fmt.Errorf("Wi-Fi passwords must use 8-63 printable ASCII characters")
			}
		}
	}
	if !c.Primary.UpdatePassword {
		c.Primary.Password = s.Config.Primary.Password
	}
	if !c.Guest.UpdatePassword {
		c.Guest.Password = s.Config.Guest.Password
	}
	for _, n := range []WiFiNetwork{c.Primary, c.Guest} {
		if n.Security != 0 && n.Password == "" {
			return c, fmt.Errorf("set a password before enabling protected Wi-Fi")
		}
	}
	if c.Enabled && !c.Primary.Band24 && !c.Primary.Band5 && !c.Guest.Band24 && !c.Guest.Band5 {
		return c, fmt.Errorf("enable at least one primary or guest band, or turn Wi-Fi off")
	}
	if c.MLO && !(c.Primary.Band24 && c.Primary.Band5 || c.Guest.Band24 && c.Guest.Band5) {
		return c, fmt.Errorf("MLO requires both bands on at least one network")
	}
	a := c.Advanced
	if !member(a.Standard24, []int{5, 11, 13}) || !member(a.Standard5, []int{6, 9, 12, 14}) || a.Width24 != 0 || !member(a.Width5, []int{0, 1, 2, 3}) || !member(a.Channel24, s.Channels24) || !member(a.Channel5, s.Channels5) {
		return c, fmt.Errorf("choose radio settings supported by this OEM firmware and country")
	}
	if !c.DFS && a.Channel5 >= 52 && a.Channel5 <= 144 {
		return c, fmt.Errorf("enable DFS or select a non-DFS 5 GHz channel")
	}
	return c, nil
}
func wifiProfile(n WiFiNetwork) map[string]any {
	return map[string]any{"ssid": n.SSID, "security_type": n.Security, "password": n.Password, "broadcast_enabled": bit(n.Broadcast), "privacy_separation": bit(n.Isolation)}
}

type wifiOp struct {
	Object, Method string
	Set, Before    map[string]any
}

func wifiPlan(old, next WiFiConfig) []wifiOp {
	ops := []wifiOp{}
	add := func(o, m string, a, z map[string]any) {
		if !reflect.DeepEqual(a, z) {
			ops = append(ops, wifiOp{o, m, a, z})
		}
	}
	both := func(v bool) map[string]any { return map[string]any{"enabled": bit(v)} }
	// Disable MLO before changing bands, and restore the desired MLO state last.
	if old.MLO {
		ops = append(ops, wifiOp{"sysinterface.wifi", "set_wifi_mlo_enabled", both(false), both(true)})
	}
	for _, entry := range []struct {
		name string
		a, z WiFiNetwork
	}{{"primary", next.Primary, old.Primary}, {"guest", next.Guest, old.Guest}} {
		obj := "sysinterface.wifi." + entry.name
		add(obj, "set_profile", wifiProfile(entry.a), wifiProfile(entry.z))
		for _, band := range []int{1, 2} {
			a, z := entry.a.Band24, entry.z.Band24
			if band == 2 {
				a, z = entry.a.Band5, entry.z.Band5
			}
			add(obj, "set_profile_enabled", map[string]any{"band": band, "enabled": bit(a)}, map[string]any{"band": band, "enabled": bit(z)})
		}
	}
	if old.DFS != next.DFS {
		add("sysinterface.wifi", "set_wifi_dfs_enabled", both(next.DFS), both(old.DFS))
	}
	if old.Advanced != next.Advanced {
		payload := func(a WiFiAdvanced) map[string]any {
			return map[string]any{"wifi_2g_standard": a.Standard24, "wifi_2g_channel": a.Channel24, "wifi_2g_bandwidth": a.Width24, "wifi_5g_standard": a.Standard5, "wifi_5g_channel": a.Channel5, "wifi_5g_bandwidth": a.Width5}
		}
		add("sysinterface.wifi", "set_advanced_settings", payload(next.Advanced), payload(old.Advanced))
	}
	if next.MLO {
		ops = append(ops, wifiOp{"sysinterface.wifi", "set_wifi_mlo_enabled", both(true), both(false)})
	}
	add("sysinterface.wifi", "set_wifi_enabled", both(next.Enabled), both(old.Enabled))
	return ops
}
func wifiEqual(a, b WiFiConfig) bool {
	a.Primary.UpdatePassword = false
	a.Guest.UpdatePassword = false
	b.Primary.UpdatePassword = false
	b.Guest.UpdatePassword = false
	return reflect.DeepEqual(a, b)
}
func applyWiFi(b oemCaller, r WiFiRequest) error {
	s, e := readWiFi(b)
	if e != nil {
		return e
	}
	if r.Revision != wifiPublic(s)["revision"] {
		return fmt.Errorf("OEM Wi-Fi settings changed; refresh before applying")
	}
	next, e := validateWiFi(r.Config, s)
	if e != nil {
		return e
	}
	if wifiEqual(s.Config, next) {
		return nil
	}
	ops := wifiPlan(s.Config, next)
	done := []wifiOp{}
	rollback := func() error {
		ok := true
		for i := len(done) - 1; i >= 0; i-- {
			o := done[i]
			if _, e := b.Call(o.Object, o.Method, o.Before); e != nil {
				ok = false
			}
		}
		if ok {
			return fmt.Errorf("Wi-Fi change failed; prior OEM settings were requested again. Refresh to verify")
		}
		return fmt.Errorf("Wi-Fi change failed and recovery is unverified. Refresh the OEM settings")
	}
	for _, op := range ops {
		done = append(done, op)
		if _, e = b.Call(op.Object, op.Method, op.Set); e != nil {
			return rollback()
		}
	}
	for i := 0; i < 10; i++ {
		v, e := readWiFi(b)
		if e == nil && wifiEqual(v.Config, next) {
			return nil
		}
		time.Sleep(500 * time.Millisecond)
	}
	return rollback()
}
