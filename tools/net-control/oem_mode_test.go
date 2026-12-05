package main

import (
	"fmt"
	"testing"
)

type modeBus struct {
	mode NetworkMode
	sets []NetworkMode
	fail bool
}

func (b *modeBus) Call(o, m string, a map[string]any) (map[string]any, error) {
	switch m {
	case "get_enabled":
		return map[string]any{"techs": b.mode.Techs}, nil
	case "get_mode":
		return map[string]any{"mode": b.mode.NR}, nil
	case "set_preferred_technmode":
		v := NetworkMode{number(a["techs"]), number(a["mode"])}
		b.sets = append(b.sets, v)
		if b.fail {
			b.fail = false
			return nil, fmt.Errorf("rejected")
		}
		b.mode = v
	}
	return map[string]any{}, nil
}
func TestNetworkModePresets(t *testing.T) {
	want := map[string]NetworkMode{"auto": {48, 0}, "lte": {16, 0}, "nsa": {48, 2}, "sa": {32, 1}}
	for name, pair := range want {
		b := &modeBus{mode: NetworkMode{51, 0}}
		if e := applyMode(b, ModeRequest{Mode: name, Revision: revision(b.mode)}); e != nil {
			t.Fatal(e)
		}
		if b.mode != pair || modePublic(b.mode)["mode"] != name {
			t.Fatalf("wrong OEM pair for %s", name)
		}
	}
}
func TestNetworkModeGuards(t *testing.T) {
	b := &modeBus{mode: networkModes["auto"]}
	for _, r := range []ModeRequest{{Mode: "invalid", Revision: revision(b.mode)}, {Mode: "sa", Revision: "stale"}} {
		if applyMode(b, r) == nil || len(b.sets) > 0 {
			t.Fatal("invalid or stale request wrote")
		}
	}
	if e := applyMode(b, ModeRequest{Mode: "auto", Revision: revision(b.mode)}); e != nil || len(b.sets) > 0 {
		t.Fatal("unchanged mode wrote")
	}
}
func TestNetworkModeRecovery(t *testing.T) {
	old := NetworkMode{51, 2}
	b := &modeBus{mode: old, fail: true}
	if applyMode(b, ModeRequest{Mode: "sa", Revision: revision(old)}) == nil {
		t.Fatal("expected failure")
	}
	if b.mode != old || len(b.sets) != 2 || b.sets[1] != old {
		t.Fatal("did not restore exact original OEM pair")
	}
}
func TestNetworkModeUnknownAndLTE(t *testing.T) {
	if modePublic(NetworkMode{51, 2})["mode"] != "custom" {
		t.Fatal("unknown mapped to Auto")
	}
	if modePublic(NetworkMode{16, 2})["mode"] != "lte" {
		t.Fatal("dormant NR preference hid LTE")
	}
}
