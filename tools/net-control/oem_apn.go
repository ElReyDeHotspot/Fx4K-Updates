package main

import (
	"encoding/json"
	"fmt"
	"regexp"
	"strings"
	"unicode"
)

type APNProfile struct {
	ID             int    `json:"id"`
	Kind           string `json:"kind"`
	Name           string `json:"name"`
	APN            string `json:"apn"`
	Username       string `json:"username"`
	Password       string `json:"password,omitempty"`
	UpdatePassword bool   `json:"update_password"`
	Auth           int    `json:"auth_type"`
	PDP            int    `json:"pdp_type"`
	IMSI           string `json:"imsi"`
	ICCID          string `json:"iccid"`
	Slot           int    `json:"slot"`
	PLMN           string `json:"plmn"`
	Active         bool   `json:"active"`
	Default        bool   `json:"default"`
	Locked         bool   `json:"locked"`
}
type APNRequest struct {
	Action     string     `json:"action"`
	Revision   string     `json:"revision"`
	Mode       string     `json:"mode"`
	Roaming    bool       `json:"roaming"`
	MobileData bool       `json:"mobile_data"`
	Preserve   bool       `json:"preserve"`
	Profile    APNProfile `json:"profile"`
}
type apnSnapshot struct {
	Mode                    string
	Roaming, Data, Preserve bool
	Current                 APNProfile
	Profiles                []APNProfile
}

func decodeAPN(v map[string]any, kind string) APNProfile {
	p := APNProfile{Kind: kind}
	raw, _ := json.Marshal(v)
	json.Unmarshal(raw, &p)
	p.Active = number(v["active"]) == 1
	p.Default = number(v["default"]) == 1 || number(v["is_default"]) == 1
	p.Locked = number(v["locked"]) == 1
	if v["auth_type"] == nil {
		p.Auth = number(v["auth"])
	}
	if v["pdp_type"] == nil {
		p.PDP = number(v["pdp"])
	}
	return p
}
func readAPN(b oemCaller) (apnSnapshot, error) {
	s := apnSnapshot{Mode: "auto", Profiles: []APNProfile{}}
	f, e := b.Call("sysinterface.modem", "get_apn_feature_enabled", nil)
	if e != nil {
		return s, e
	}
	if number(f["dynamic_apn"]) == 1 {
		s.Mode = "plmn"
	} else if number(f["custom_apn"]) == 1 {
		s.Mode = "custom"
	}
	index, e := b.Call("sysinterface.modem", "get_active_profile_index", map[string]any{"type": 0})
	if e != nil {
		return s, e
	}
	current, e := b.Call("sysinterface.modem", "get_profile", map[string]any{"type": 0, "index": number(index["index"])})
	if e != nil {
		return s, e
	}
	s.Current = decodeAPN(current, "modem")
	s.Current.ID = number(index["index"])
	for _, name := range []string{"multiapn", "dynamicapn"} {
		v, e := b.Call("sysinterface.modem."+name, "get_list", nil)
		if e != nil {
			return s, e
		}
		kind := "custom"
		if name == "dynamicapn" {
			kind = "dynamic"
		}
		if rows, ok := v["list"].([]any); ok {
			for _, row := range rows {
				if m, ok := row.(map[string]any); ok {
					s.Profiles = append(s.Profiles, decodeAPN(m, kind))
				}
			}
		}
	}
	for _, name := range []string{"roaming", "cellulardata"} {
		v, e := b.Call("sysinterface.modem."+name, "get_enabled", nil)
		if e != nil {
			return s, e
		}
		if name == "roaming" {
			s.Roaming = number(v["enabled"]) == 1
		} else {
			s.Data = number(v["enabled"]) == 1
		}
	}
	v, e := b.Call("sysinterface.modem", "get_factory_reset_preserve_apn_enabled", nil)
	if e != nil {
		return s, e
	}
	s.Preserve = number(v["enabled"]) == 1
	return s, nil
}
func publicAPN(p APNProfile) map[string]any {
	has := p.Password != ""
	p.Password = ""
	b, _ := json.Marshal(p)
	v := map[string]any{}
	json.Unmarshal(b, &v)
	v["has_password"] = has
	return v
}
func apnPublic(s apnSnapshot) map[string]any {
	profiles := []map[string]any{}
	for _, p := range s.Profiles {
		profiles = append(profiles, publicAPN(p))
	}
	v := map[string]any{"mode": s.Mode, "roaming": s.Roaming, "mobile_data": s.Data, "preserve": s.Preserve, "current": publicAPN(s.Current), "profiles": profiles}
	v["revision"] = revision(v)
	return v
}

var apnName = regexp.MustCompile(`^[A-Za-z0-9._-]{1,64}$`)
var profileName = regexp.MustCompile(`^[A-Za-z0-9]{1,64}$`)

func digits(s string, n ...int) bool {
	if s == "" {
		return true
	}
	ok := false
	for _, v := range n {
		if len(s) == v {
			ok = true
		}
	}
	for _, r := range s {
		if r < '0' || r > '9' {
			return false
		}
	}
	return ok
}
func validateAPN(p APNProfile) error {
	if p.Kind != "custom" && p.Kind != "dynamic" {
		return fmt.Errorf("choose a custom or PLMN profile")
	}
	if !profileName.MatchString(p.Name) || !apnName.MatchString(p.APN) {
		return fmt.Errorf("use an alphanumeric profile name and a valid APN, each up to 64 characters")
	}
	if !member(p.Auth, []int{0, 1, 2, 3}) || !member(p.PDP, []int{0, 2, 3}) {
		return fmt.Errorf("choose an OEM authentication and IP connection type")
	}
	for _, s := range []string{p.Username, p.Password} {
		if len(s) > 64 || strings.ContainsFunc(s, unicode.IsControl) {
			return fmt.Errorf("APN credentials must contain at most 64 printable UTF-8 bytes")
		}
	}
	if !digits(p.IMSI, 15) || !digits(p.ICCID, 19, 20) {
		return fmt.Errorf("IMSI and ICCID must be blank or valid SIM identifiers")
	}
	if p.Kind == "dynamic" && (!member(p.Slot, []int{-1, 0, 1}) || p.PLMN == "" || !digits(p.PLMN, 5, 6)) {
		return fmt.Errorf("choose a SIM slot and a 5-6 digit PLMN")
	}
	return nil
}
func apnPayload(p APNProfile, id bool) map[string]any {
	v := map[string]any{"name": p.Name, "apn": p.APN, "username": p.Username, "password": p.Password, "auth_type": p.Auth, "pdp_type": p.PDP, "active": bit(p.Active)}
	if id {
		v["id"] = p.ID
	}
	if p.Kind == "dynamic" {
		v["slot"] = p.Slot
		v["plmn"] = p.PLMN
	} else {
		v["imsi"] = p.IMSI
		v["iccid"] = p.ICCID
		if !id {
			v["default"] = 0
		}
	}
	return v
}
func apnObject(kind string) string {
	if kind == "dynamic" {
		return "sysinterface.modem.dynamicapn"
	}
	return "sysinterface.modem.multiapn"
}
func apnFeatures(mode string) map[string]any {
	return map[string]any{"auto_apn": bit(mode == "auto"), "custom_apn": bit(mode == "custom"), "dynamic_apn": bit(mode == "plmn")}
}
func applyAPN(b oemCaller, r APNRequest) error {
	s, e := readAPN(b)
	if e != nil {
		return e
	}
	if r.Revision != apnPublic(s)["revision"] {
		return fmt.Errorf("OEM APN settings changed; refresh before applying")
	}
	switch r.Action {
	case "settings":
		if r.Mode != "auto" && r.Mode != "custom" && r.Mode != "plmn" {
			return fmt.Errorf("choose automatic, custom or PLMN APN selection")
		}
		ops := []wifiOp{{"sysinterface.modem", "set_apn_feature_enabled", apnFeatures(r.Mode), apnFeatures(s.Mode)}, {"sysinterface.modem.roaming", "set_enabled", map[string]any{"enabled": bit(r.Roaming)}, map[string]any{"enabled": bit(s.Roaming)}}, {"sysinterface.modem.cellulardata", "set_enabled", map[string]any{"enabled": bit(r.MobileData)}, map[string]any{"enabled": bit(s.Data)}}, {"sysinterface.modem", "set_factory_reset_preserve_apn_enabled", map[string]any{"enabled": bit(r.Preserve)}, map[string]any{"enabled": bit(s.Preserve)}}}
		done := []wifiOp{}
		for _, o := range ops {
			if revision(o.Set) == revision(o.Before) {
				continue
			}
			done = append(done, o)
			if _, e = b.Call(o.Object, o.Method, o.Set); e != nil {
				for i := len(done) - 1; i >= 0; i-- {
					x := done[i]
					b.Call(x.Object, x.Method, x.Before)
				}
				return fmt.Errorf("APN settings failed; prior settings were requested again. Refresh to verify")
			}
		}
		v, e := readAPN(b)
		if e != nil || v.Mode != r.Mode || v.Roaming != r.Roaming || v.Data != r.MobileData || v.Preserve != r.Preserve {
			for i := len(done) - 1; i >= 0; i-- {
				o := done[i]
				b.Call(o.Object, o.Method, o.Before)
			}
			return fmt.Errorf("APN readback did not match; prior settings were requested again. Refresh before retrying")
		}
		return nil
	case "add", "edit", "activate", "delete", "restore":
		p := r.Profile
		var old APNProfile
		found := false
		for _, v := range s.Profiles {
			if v.Kind == p.Kind && v.ID == p.ID && (p.Kind != "dynamic" || v.Slot == p.Slot) {
				old = v
				found = true
			}
		}
		if r.Action != "add" && (!found || old.Locked) {
			return fmt.Errorf("select an unlocked OEM profile")
		}
		if p.Kind != "custom" && p.Kind != "dynamic" {
			return fmt.Errorf("select an OEM profile type")
		}
		if r.Action == "add" || r.Action == "edit" {
			if r.Action == "add" {
				p.Active = false
				p.Default = false
				p.Locked = false
			}
			if r.Action == "edit" {
				p.Active = old.Active
				p.Default = old.Default
				if !p.UpdatePassword {
					p.Password = old.Password
				}
			}
			if e = validateAPN(p); e != nil {
				return e
			}
			method := "add_profile"
			if r.Action == "edit" {
				method = "update_profile"
			}
			if _, e = b.Call(apnObject(p.Kind), method, apnPayload(p, r.Action == "edit")); e != nil {
				return e
			}
			after, e := readAPN(b)
			if e != nil {
				return fmt.Errorf("profile request was accepted; refresh to verify before retrying")
			}
			for _, v := range after.Profiles {
				sameID := v.ID == p.ID && (p.Kind != "dynamic" || v.Slot == p.Slot)
				existed := false
				for _, prev := range s.Profiles {
					if prev.Kind == v.Kind && prev.ID == v.ID && (v.Kind != "dynamic" || prev.Slot == v.Slot) {
						existed = true
					}
				}
				identityOK := (r.Action == "edit" && sameID) || (r.Action == "add" && !existed)
				bindingOK := (p.Kind == "custom" && v.IMSI == p.IMSI && v.ICCID == p.ICCID) || (p.Kind == "dynamic" && v.Slot == p.Slot && v.PLMN == p.PLMN)
				if identityOK && bindingOK && v.Kind == p.Kind && v.Name == p.Name && v.APN == p.APN && v.Auth == p.Auth && v.PDP == p.PDP && v.Username == p.Username && v.Password == p.Password {
					return nil
				}
			}
			if r.Action == "edit" {
				b.Call(apnObject(old.Kind), "update_profile", apnPayload(old, true))
			}
			return fmt.Errorf("profile readback did not match; refresh before retrying")
		}
		args := map[string]any{"id": old.ID}
		if old.Kind == "dynamic" {
			args["slot"] = old.Slot
		}
		if r.Action == "delete" {
			if old.Active || old.Default {
				return fmt.Errorf("activate another profile before deleting; OEM defaults are retained")
			}
			_, e = b.Call(apnObject(old.Kind), "delete_profile", args)
			if e != nil {
				return e
			}
			after, e := readAPN(b)
			if e != nil {
				return fmt.Errorf("deletion may have completed; refresh before retrying")
			}
			for _, v := range after.Profiles {
				if v.Kind == old.Kind && v.ID == old.ID && (old.Kind != "dynamic" || v.Slot == old.Slot) {
					return fmt.Errorf("profile deletion was not verified")
				}
			}
			return nil
		}
		if r.Action == "restore" {
			if old.Kind != "custom" || !old.Default {
				return fmt.Errorf("choose an OEM default profile")
			}
			_, e = b.Call(apnObject(old.Kind), "restore_default_profile", args)
			return e
		}
		mode := "custom"
		if old.Kind == "dynamic" {
			mode = "plmn"
		}
		if _, e = b.Call("sysinterface.modem", "set_apn_feature_enabled", apnFeatures(mode)); e != nil {
			return e
		}
		if _, e = b.Call(apnObject(old.Kind), "activate_profile", args); e != nil {
			b.Call("sysinterface.modem", "set_apn_feature_enabled", apnFeatures(s.Mode))
			return e
		}
		after, e := readAPN(b)
		if e != nil {
			return fmt.Errorf("activation requested; refresh to verify the connection")
		}
		for _, v := range after.Profiles {
			if v.Kind == old.Kind && v.ID == old.ID && (old.Kind != "dynamic" || v.Slot == old.Slot) && v.Active {
				return nil
			}
		}
		return fmt.Errorf("APN activation has not been verified; refresh before retrying")
	default:
		return fmt.Errorf("choose an APN action")
	}
}
