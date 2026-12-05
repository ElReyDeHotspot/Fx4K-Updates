package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"github.com/honeybbq/goubus/v2"
	"time"
)

type oemCaller interface {
	Call(string, string, map[string]any) (map[string]any, error)
}
type oemBus struct{ client *goubus.Client }

func newOEM() (*oemBus, error) {
	if e := rootCheck(); e != nil {
		return nil, e
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	c, e := goubus.NewClient(ctx, "/var/run/ubus/ubus.sock")
	if e != nil {
		return nil, fmt.Errorf("OEM settings service is unavailable")
	}
	return &oemBus{c}, nil
}
func (b *oemBus) Call(object, method string, args map[string]any) (map[string]any, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if args == nil {
		args = map[string]any{}
	}
	v, e := b.client.Call(ctx, object, method, args)
	if e != nil {
		return nil, fmt.Errorf("OEM %s.%s did not complete", object, method)
	}
	out := map[string]any{}
	if e = v.Unmarshal(&out); e != nil {
		if method[:min(3, len(method))] == "get" {
			return nil, fmt.Errorf("OEM response could not be read")
		}
		return out, nil
	}
	if out["error"] != nil || out["success"] == false {
		return nil, fmt.Errorf("OEM settings were rejected")
	}
	return out, nil
}
func number(v any) int {
	switch x := v.(type) {
	case float64:
		return int(x)
	case int:
		return x
	case int32:
		return int(x)
	case uint32:
		return int(x)
	case bool:
		if x {
			return 1
		}
		return 0
	case json.Number:
		n, _ := x.Int64()
		return int(n)
	}
	return 0
}
func textValue(v any) string { s, _ := v.(string); return s }
func bit(v bool) int {
	if v {
		return 1
	}
	return 0
}
func revision(v any) string { b, _ := json.Marshal(v); return fmt.Sprintf("%x", sha256.Sum256(b)) }
func oemOperation(command string) {
	b, e := newOEM()
	if e != nil {
		output(nil, e)
	}
	defer b.client.Close()
	switch command {
	case "mode-status":
		v, e := readMode(b)
		if e != nil {
			output(nil, e)
		}
		output(modePublic(v), nil)
	case "mode-apply":
		var r ModeRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := applyMode(b, r)
		output(map[string]bool{"success": e == nil}, e)

	case "wifi-status":
		v, e := readWiFi(b)
		if e != nil {
			output(nil, e)
		}
		output(wifiPublic(v), nil)
	case "wifi-apply":
		var r WiFiRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := applyWiFi(b, r)
		output(map[string]bool{"success": e == nil}, e)
	case "apn-status":
		v, e := readAPN(b)
		if e != nil {
			output(nil, e)
		}
		output(apnPublic(v), nil)
	case "apn-apply":
		var r APNRequest
		if e := input(&r); e != nil {
			output(nil, e)
		}
		e := applyAPN(b, r)
		output(map[string]bool{"success": e == nil}, e)
	}
}
