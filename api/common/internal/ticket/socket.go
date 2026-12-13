package ticket

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
)

// SocketClaims is a ws_ticket: the one-time pass api/realtime accepts on its
// WebSocket (api.md §2.5). It signs with the upload key but carries the prefix
// ws1, so it never verifies as an upload ticket.
type SocketClaims struct {
	KID       string `json:"kid"`
	JTI       string `json:"jti"`
	AccountID string `json:"account_id"`
	IAT       int64  `json:"iat"`
	EXP       int64  `json:"exp"`
}

// IssueSocket returns an encoded ws_ticket good for ttl.
func (s *Signer) IssueSocket(accountID string, ttl time.Duration, now time.Time) (string, SocketClaims) {
	c := SocketClaims{KID: s.kid, JTI: uuid.NewString(), AccountID: accountID, IAT: now.Unix(), EXP: now.Add(ttl).Unix()}
	payload, _ := json.Marshal(c) // plain struct; cannot fail
	head := "ws1." + base64.RawURLEncoding.EncodeToString(payload)
	return head + "." + base64.RawURLEncoding.EncodeToString(ed25519.Sign(s.key, []byte(head))), c
}

var ErrBadSocketTicket = errors.New("bad socket ticket")

// VerifySocket checks a ws_ticket's prefix, signature and expiry.
func VerifySocket(raw string, pub ed25519.PublicKey, now time.Time) (*SocketClaims, error) {
	parts := strings.Split(raw, ".")
	if len(parts) != 3 || parts[0] != "ws1" {
		return nil, ErrBadSocketTicket
	}
	sig, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil || !ed25519.Verify(pub, []byte(parts[0]+"."+parts[1]), sig) {
		return nil, ErrBadSocketTicket
	}
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return nil, ErrBadSocketTicket
	}
	var c SocketClaims
	if err := json.Unmarshal(payload, &c); err != nil || c.EXP <= now.Unix() {
		return nil, ErrBadSocketTicket
	}
	return &c, nil
}
