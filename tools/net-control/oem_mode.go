package main

import (
	"fmt"
	"time"
)

type NetworkMode struct {
	Techs int `json:"techs"`
	NR    int `json:"nr_mode"`
}
type ModeRequest struct {
	Revision string `json:"revision"`
	Mode     string `json:"mode"`
}

var networkModes = map[string]NetworkMode{"auto": {48, 0}, "lte": {16, 0}, "nsa": {48, 2}, "sa": {32, 1}}

func readMode(b oemCaller) (NetworkMode, error) {
	t, e := b.Call("sysinterface.modem.radiotechnologies", "get_enabled", nil)
	if e != nil {
		return NetworkMode{}, e
	}
	n, e := b.Call("sysinterface.modem.nr5gdisable", "get_mode", nil)
	if e != nil {
		return NetworkMode{}, e
	}
	if t["techs"] == nil || n["mode"] == nil {
		return NetworkMode{}, fmt.Errorf("OEM network mode was not reported")
	}
	return NetworkMode{number(t["techs"]), number(n["mode"])}, nil
}
func modePublic(m NetworkMode) map[string]any {
	name := "custom"
	for k, v := range networkModes {
		if v == m {
			name = k
		}
	}
	// LTE may retain a dormant 5G preference in OEM firmware.
	if m.Techs == 16 {
		name = "lte"
	}
	return map[string]any{"mode": name, "techs": m.Techs, "nr_mode": m.NR, "revision": revision(m)}
}
func setMode(b oemCaller, m NetworkMode) error {
	_, e := b.Call("sysinterface.modem.radiotechnologies", "set_preferred_technmode", map[string]any{"techs": m.Techs, "mode": m.NR})
	return e
}
func applyMode(b oemCaller, r ModeRequest) error {
	next, ok := networkModes[r.Mode]
	if !ok {
		return fmt.Errorf("choose Auto, LTE, NSA or SA")
	}
	old, e := readMode(b)
	if e != nil {
		return e
	}
	if r.Revision != revision(old) {
		return fmt.Errorf("network mode changed; refresh before applying")
	}
	if old == next {
		return nil
	}
	if e = setMode(b, next); e == nil {
		for i := 0; i < 20; i++ {
			v, err := readMode(b)
			if err == nil && v == next {
				return nil
			}
			time.Sleep(500 * time.Millisecond)
		}
	}
	if e = setMode(b, old); e != nil {
		return fmt.Errorf("network mode change failed and recovery is unverified; refresh before retrying")
	}
	v, e := readMode(b)
	if e == nil && v == old {
		return fmt.Errorf("network mode change failed; original mode restored")
	}
	return fmt.Errorf("network mode change failed; original mode requested again. Refresh to verify")
}
