package service

import (
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"fmt"
	"testing"
	"time"
)

func signV1(secret string, ts int64, body []byte) string {
	mac := hmac.New(sha512.New, []byte(secret))
	fmt.Fprintf(mac, "%d.", ts)
	mac.Write(body)
	return hex.EncodeToString(mac.Sum(nil))
}

func TestPaystackSignatureNeedsTheSecretTheTimeAndTheBody(t *testing.T) {
	body := []byte(`{"event":"charge.success","data":{"reference":"apr_1"}}`)
	now := time.Unix(1_800_000_000, 0)
	ts := now.Unix() - 30
	good := signV1("whsec_new", ts, body)
	cases := []struct {
		name    string
		header  string
		secrets []string
		body    []byte
		want    bool
	}{
		{"current secret", fmt.Sprintf("t=%d,v1=k1:%s", ts, good), []string{"whsec_new"}, body, true},
		{"rotation: Paystack sends one v1 per live secret", fmt.Sprintf("t=%d,v1=k0:%s,v1=k1:%s", ts, signV1("whsec_old", ts, body), good), []string{"whsec_new"}, body, true},
		{"rotation on our side: the previous secret still passes", fmt.Sprintf("t=%d,v1=k0:%s", ts, signV1("whsec_old", ts, body)), []string{"whsec_new", "whsec_old"}, body, true},
		{"no key id", fmt.Sprintf("t=%d,v1=%s", ts, good), []string{"whsec_new"}, body, false},
		{"empty key id", fmt.Sprintf("t=%d,v1=:%s", ts, good), []string{"whsec_new"}, body, false},
		{"wrong secret", fmt.Sprintf("t=%d,v1=k1:%s", ts, good), []string{"whsec_other"}, body, false},
		{"changed body", fmt.Sprintf("t=%d,v1=k1:%s", ts, good), []string{"whsec_new"}, []byte(`{"event":"charge.success","data":{"reference":"apr_2"}}`), false},
		{"changed timestamp", fmt.Sprintf("t=%d,v1=k1:%s", ts+1, good), []string{"whsec_new"}, body, false},
		{"too old", fmt.Sprintf("t=%d,v1=k1:%s", now.Unix()-301, signV1("whsec_new", now.Unix()-301, body)), []string{"whsec_new"}, body, false},
		{"too far ahead", fmt.Sprintf("t=%d,v1=k1:%s", now.Unix()+301, signV1("whsec_new", now.Unix()+301, body)), []string{"whsec_new"}, body, false},
		{"two timestamps", fmt.Sprintf("t=%d,t=%d,v1=k1:%s", ts, ts, good), []string{"whsec_new"}, body, false},
		{"no timestamp", "v1=k1:" + good, []string{"whsec_new"}, body, false},
		{"no secret set", fmt.Sprintf("t=%d,v1=k1:%s", ts, good), nil, body, false},
		{"no header", "", []string{"whsec_new"}, body, false},
	}
	for _, c := range cases {
		if got := verifyPaystackSignature(c.body, c.header, c.secrets, now); got != c.want {
			t.Errorf("%s: got %v", c.name, got)
		}
	}
}

func TestLegacySignatureOnlyWithASecretKey(t *testing.T) {
	body := []byte(`{"event":"charge.success"}`)
	sign := func(key string) string {
		mac := hmac.New(sha512.New, []byte(key))
		mac.Write(body)
		return hex.EncodeToString(mac.Sum(nil))
	}
	if !verifyLegacySignature(body, sign("sk_live_x"), "sk_live_x") {
		t.Error("a secret key's signature should pass")
	}
	if verifyLegacySignature(body, sign("rk_live_x"), "rk_live_x") {
		t.Error("Paystack never signs with a restricted key, so one must not verify")
	}
	if verifyLegacySignature(body, sign("sk_live_x"), "") {
		t.Error("no key must not verify")
	}
}
