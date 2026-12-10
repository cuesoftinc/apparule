package service

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"testing"
	"time"
)

func TestStripeSignedAcceptsEitherEndpointSecret(t *testing.T) {
	now := time.Now()
	body := []byte(`{"id":"evt_1","type":"account.updated"}`)
	if !stripeSigned("whsec_platform", "whsec_connect", body, signedForTest(body, "whsec_connect", now), now) {
		t.Fatal("an event signed by the connected-accounts endpoint was refused")
	}
	if !stripeSigned("whsec_platform", "whsec_connect", body, signedForTest(body, "whsec_platform", now), now) {
		t.Fatal("an event signed by the platform endpoint was refused")
	}
	if stripeSigned("whsec_platform", "whsec_connect", body, signedForTest(body, "whsec_other", now), now) {
		t.Fatal("an event signed by an unknown secret was accepted")
	}
	if stripeSigned("whsec_platform", "", body, signedForTest(body, "", now), now) {
		t.Fatal("an empty connect secret accepted an unsigned event")
	}
}

func signedForTest(body []byte, secret string, at time.Time) string {
	ts := fmt.Sprint(at.Unix())
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(ts + "."))
	mac.Write(body)
	return "t=" + ts + ",v1=" + hex.EncodeToString(mac.Sum(nil))
}
