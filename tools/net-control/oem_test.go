package main

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

type fakeOEM struct {
	wifi   wifiSnapshot
	apn    apnSnapshot
	writes []wifiOp
	fail   string
}

func fixture() *fakeOEM {
	return &fakeOEM{wifi: wifiSnapshot{Config: WiFiConfig{Enabled: true, DFS: true, Primary: WiFiNetwork{SSID: "Primary", Security: 7, Password: "private-original", Broadcast: true, Band24: true, Band5: true}, Guest: WiFiNetwork{SSID: "Guest", Security: 7, Password: "guest-original", Isolation: true}, Advanced: WiFiAdvanced{Standard24: 13, Standard5: 14, Width5: 3}}, Channels24: []int{0, 1, 6, 11}, Channels5: []int{0, 36, 52, 128, 161}}, apn: apnSnapshot{Mode: "auto", Data: true, Preserve: true, Current: APNProfile{ID: 1, Kind: "modem", APN: "carrier.example", PDP: 3}, Profiles: []APNProfile{{ID: 1, Kind: "custom", Name: "Saved", APN: "saved.example", Password: "private-apn", PDP: 3}}}}
}
func (b *fakeOEM) Call(o, m string, a map[string]any) (map[string]any, error) {
	if strings.HasPrefix(m, "set_") || strings.HasSuffix(m, "_profile") {
		if !strings.HasPrefix(m, "get_") {
			b.writes = append(b.writes, wifiOp{Object: o, Method: m, Set: a})
			if b.fail == m {
				b.fail = ""
				return nil, fmt.Errorf("simulated failure")
			}
		}
	}
	c := &b.wifi.Config
	if o == "sysinterface.wifi" {
		switch m {
		case "get_wifi_ap_settings":
			return map[string]any{"enabled": bit(c.Enabled), "dfs_enabled": bit(c.DFS), "mlo_enabled": bit(c.MLO)}, nil
		case "get_advanced_settings":
			raw, _ := json.Marshal(c.Advanced)
			v := map[string]any{}
			json.Unmarshal(raw, &v)
			return v, nil
		case "get_wifi24_chlist":
			return map[string]any{"wifi24_channel_list": "1,6,11"}, nil
		case "get_wifi5_chlist":
			return map[string]any{"wifi5_channel_list": "36,52,128,161"}, nil
		case "set_wifi_mlo_enabled":
			c.MLO = number(a["enabled"]) == 1
		case "set_wifi_enabled":
			c.Enabled = number(a["enabled"]) == 1
		case "set_wifi_dfs_enabled":
			c.DFS = number(a["enabled"]) == 1
		case "set_advanced_settings":
			raw, _ := json.Marshal(a)
			json.Unmarshal(raw, &c.Advanced)
		}
		return map[string]any{}, nil
	}
	if strings.HasPrefix(o, "sysinterface.wifi.") {
		n := &c.Primary
		if strings.HasSuffix(o, "guest") {
			n = &c.Guest
		}
		switch m {
		case "get_profile":
			return wifiProfile(*n), nil
		case "get_profile_enabled":
			v := n.Band24
			if number(a["band"]) == 2 {
				v = n.Band5
			}
			return map[string]any{"enabled": bit(v)}, nil
		case "set_profile":
			n.SSID = textValue(a["ssid"])
			n.Security = number(a["security_type"])
			n.Password = textValue(a["password"])
			n.Broadcast = number(a["broadcast_enabled"]) == 1
			n.Isolation = number(a["privacy_separation"]) == 1
		case "set_profile_enabled":
			if number(a["band"]) == 1 {
				n.Band24 = number(a["enabled"]) == 1
			} else {
				n.Band5 = number(a["enabled"]) == 1
			}
		}
		return map[string]any{}, nil
	}
	s := &b.apn
	if o == "sysinterface.modem" {
		switch m {
		case "get_apn_feature_enabled":
			return apnFeatures(s.Mode), nil
		case "get_active_profile_index":
			return map[string]any{"index": 1}, nil
		case "get_profile":
			return apnPayload(s.Current, true), nil
		case "get_factory_reset_preserve_apn_enabled":
			return map[string]any{"enabled": bit(s.Preserve)}, nil
		case "set_factory_reset_preserve_apn_enabled":
			s.Preserve = number(a["enabled"]) == 1
		case "set_apn_feature_enabled":
			s.Mode = "auto"
			if number(a["custom_apn"]) == 1 {
				s.Mode = "custom"
			}
			if number(a["dynamic_apn"]) == 1 {
				s.Mode = "plmn"
			}
		}
		return map[string]any{}, nil
	}
	if o == "sysinterface.modem.roaming" || o == "sysinterface.modem.cellulardata" {
		v := &s.Data
		if strings.HasSuffix(o, "roaming") {
			v = &s.Roaming
		}
		if m == "get_enabled" {
			return map[string]any{"enabled": bit(*v)}, nil
		}
		*v = number(a["enabled"]) == 1
		return map[string]any{}, nil
	}
	kind := "custom"
	if strings.HasSuffix(o, "dynamicapn") {
		kind = "dynamic"
	}
	if m == "get_list" {
		rows := []any{}
		for _, p := range s.Profiles {
			if p.Kind == kind {
				v := apnPayload(p, true)
				v["locked"] = bit(p.Locked)
				v["default"] = bit(p.Default)
				rows = append(rows, v)
			}
		}
		return map[string]any{"list": rows}, nil
	}
	if m == "add_profile" {
		p := decodeAPN(a, kind)
		p.ID = 10
		s.Profiles = append(s.Profiles, p)
	}
	for i, p := range s.Profiles {
		if p.ID != number(a["id"]) || p.Kind != kind {
			continue
		}
		switch m {
		case "update_profile":
			s.Profiles[i] = decodeAPN(a, kind)
		case "delete_profile":
			s.Profiles = append(s.Profiles[:i], s.Profiles[i+1:]...)
		case "activate_profile":
			s.Profiles[i].Active = true
		}
		break
	}
	return map[string]any{}, nil
}
func TestOEMSecretsRedacted(t *testing.T) {
	b := fixture()
	for _, v := range []any{wifiPublic(b.wifi), apnPublic(b.apn)} {
		raw, _ := json.Marshal(v)
		if strings.Contains(string(raw), "original") || strings.Contains(string(raw), "private-apn") {
			t.Fatal("private credential disclosed")
		}
	}
}
func TestWiFiNoOpAndStale(t *testing.T) {
	b := fixture()
	r := WiFiRequest{Revision: wifiPublic(b.wifi)["revision"].(string), Config: b.wifi.Config}
	r.Config.Primary.Password = ""
	r.Config.Guest.Password = ""
	if e := applyWiFi(b, r); e != nil || len(b.writes) != 0 {
		t.Fatalf("no-op %v %v", e, b.writes)
	}
	r.Revision = "stale"
	if applyWiFi(b, r) == nil || len(b.writes) > 0 {
		t.Fatal("stale write")
	}
}
func TestWiFiValidation(t *testing.T) {
	b := fixture()
	for _, change := range []func(*WiFiConfig){func(c *WiFiConfig) { c.Primary.SSID = strings.Repeat("x", 33) }, func(c *WiFiConfig) { c.Primary.SSID = "bad\nssid" }, func(c *WiFiConfig) { c.Primary.UpdatePassword = true; c.Primary.Password = "short" }, func(c *WiFiConfig) { c.MLO = true; c.Primary.Band5 = false }, func(c *WiFiConfig) { c.DFS = false; c.Advanced.Channel5 = 128 }, func(c *WiFiConfig) { c.Advanced.Channel24 = 99 }} {
		c := b.wifi.Config
		change(&c)
		if _, e := validateWiFi(c, b.wifi); e == nil {
			t.Fatal("accepted invalid Wi-Fi configuration")
		}
	}
}
func TestWiFiOrderAndRecovery(t *testing.T) {
	b := fixture()
	b.wifi.Config.MLO = true
	original := b.wifi.Config
	c := original
	c.Primary.SSID = "Changed"
	c.Advanced.Channel24 = 6
	r := WiFiRequest{Revision: wifiPublic(b.wifi)["revision"].(string), Config: c}
	b.fail = "set_advanced_settings"
	if applyWiFi(b, r) == nil {
		t.Fatal("missing failure")
	}
	if !wifiEqual(original, b.wifi.Config) {
		t.Fatal("rollback failed")
	}
	if b.writes[0].Method != "set_wifi_mlo_enabled" || number(b.writes[0].Set["enabled"]) != 0 {
		t.Fatal("MLO must be disabled first")
	}
}
func TestWiFiNativeIntegerPayload(t *testing.T) {
	b := fixture()
	c := b.wifi.Config
	c.Advanced.Channel24 = 6
	for _, op := range wifiPlan(b.wifi.Config, c) {
		if op.Method == "set_advanced_settings" {
			for _, v := range op.Set {
				if _, ok := v.(int); !ok {
					t.Fatal("OEM integer encoded as float")
				}
			}
		}
	}
}
func TestAPNSettingsRecovery(t *testing.T) {
	b := fixture()
	r := APNRequest{Action: "settings", Revision: apnPublic(b.apn)["revision"].(string), Mode: "custom", Roaming: true, MobileData: true, Preserve: true}
	b.fail = "set_enabled"
	if applyAPN(b, r) == nil || b.apn.Mode != "auto" || b.apn.Roaming {
		t.Fatal("APN settings rollback failed")
	}
}
func TestAPNProfileLifecycle(t *testing.T) {
	b := fixture()
	r := APNRequest{Action: "edit", Revision: apnPublic(b.apn)["revision"].(string), Profile: b.apn.Profiles[0]}
	r.Profile.Password = ""
	r.Profile.APN = "new.example"
	if e := applyAPN(b, r); e != nil {
		t.Fatal(e)
	}
	if b.apn.Profiles[0].Password != "private-apn" {
		t.Fatal("blank password must preserve saved value")
	}
	r.Action = "activate"
	r.Revision = apnPublic(b.apn)["revision"].(string)
	if e := applyAPN(b, r); e != nil {
		t.Fatal(e)
	}
	r.Action = "delete"
	r.Revision = apnPublic(b.apn)["revision"].(string)
	if applyAPN(b, r) == nil {
		t.Fatal("deleted active profile")
	}
	b.apn.Profiles[0].Active = false
	r.Revision = apnPublic(b.apn)["revision"].(string)
	if e := applyAPN(b, r); e != nil || len(b.apn.Profiles) != 0 {
		t.Fatalf("delete failed %v", e)
	}
}
func TestAPNValidation(t *testing.T) {
	p := APNProfile{Kind: "custom", Name: "Valid", APN: "fast.example", PDP: 3}
	for _, change := range []func(*APNProfile){func(p *APNProfile) { p.PDP = 1 }, func(p *APNProfile) { p.Auth = 9 }, func(p *APNProfile) { p.APN = "bad;apn" }, func(p *APNProfile) { p.Password = "bad\npassword" }, func(p *APNProfile) { p.Kind = "dynamic"; p.PLMN = "abc" }} {
		c := p
		change(&c)
		if validateAPN(c) == nil {
			t.Fatal("invalid APN accepted")
		}
	}
}

func TestOEMNativeAPNFieldNames(t *testing.T) {
	p := decodeAPN(map[string]any{"id": 1, "auth": 2, "pdp": 3, "is_default": 1}, "custom")
	if p.Auth != 2 || p.PDP != 3 || !p.Default {
		t.Fatal("OEM APN fields were lost")
	}
}
