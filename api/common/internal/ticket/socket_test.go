package ticket

import (
	"crypto/ed25519"
	"strings"
	"testing"
	"time"
)

func TestSocketTicketSignsAndExpires(t *testing.T) {
	key := ed25519.NewKeyFromSeed(make([]byte, ed25519.SeedSize))
	pub := key.Public().(ed25519.PublicKey)
	s := NewSigner("k", key, time.Minute)
	now := time.Unix(1_800_000_000, 0)
	raw, claims := s.IssueSocket("acct-1", 60*time.Second, now)

	if !strings.HasPrefix(raw, "ws1.") || claims.EXP-claims.IAT != 60 {
		t.Fatalf("ticket %q claims %+v", raw, claims)
	}
	got, err := VerifySocket(raw, pub, now.Add(59*time.Second))
	if err != nil || got.AccountID != "acct-1" || got.JTI != claims.JTI {
		t.Fatalf("verify: %v %+v", err, got)
	}
	if _, err := VerifySocket(raw, pub, now.Add(61*time.Second)); err == nil {
		t.Fatal("an expired ticket verified")
	}
	other := ed25519.NewKeyFromSeed([]byte("0123456789abcdef0123456789abcdef")).Public().(ed25519.PublicKey)
	if _, err := VerifySocket(raw, other, now); err == nil {
		t.Fatal("a ticket verified under another key")
	}
	if _, err := VerifySocket("v1"+strings.TrimPrefix(raw, "ws1"), pub, now); err == nil {
		t.Fatal("the prefix is part of what is signed")
	}
	upload, _ := s.Issue(Request{AccountID: "acct-1", Target: Target{Kind: "attachment", ID: "x"}, MaxFiles: 1, MaxBytes: 1}, now)
	if _, err := VerifySocket(upload, pub, now); err == nil {
		t.Fatal("an upload ticket opened a socket")
	}
}
