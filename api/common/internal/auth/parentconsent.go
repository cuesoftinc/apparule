package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrConsentLinkInvalid covers every link that was not signed by this server
// for a request: a wrong length, a bad encoding or a signature that does not
// match. The caller is never told which.
var ErrConsentLinkInvalid = errors.New("parent consent link invalid")

const consentLinkLength = 16 + 8 + sha256.Size

func consentMAC(secret string, payload []byte) []byte {
	return linkMAC("parent-consent", secret, payload)
}

// linkMAC signs a link payload for one purpose; a token signed for one purpose never opens another's.
func linkMAC(purpose, secret string, payload []byte) []byte {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte(purpose + "\x00"))
	m.Write(payload)
	return m.Sum(nil)
}

// SignConsentLink is the token of a parent consent request's emailed link: the
// request id and its expiry, signed with the server secret. The same request
// and expiry always give the same token, so a reminder carries the same link.
func SignConsentLink(secret, requestID string, expires time.Time) (string, error) {
	id, err := uuid.Parse(requestID)
	if err != nil {
		return "", err
	}
	payload := make([]byte, 24, consentLinkLength)
	copy(payload, id[:])
	binary.BigEndian.PutUint64(payload[16:], uint64(expires.Unix()))
	return base64.RawURLEncoding.EncodeToString(append(payload, consentMAC(secret, payload)...)), nil
}

// OpenConsentLink checks a token's signature and returns the request id and
// the expiry it was signed with. Whether it has expired is the caller's check.
func OpenConsentLink(secret, token string) (string, time.Time, error) {
	if len(token) > 2*consentLinkLength {
		return "", time.Time{}, ErrConsentLinkInvalid
	}
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != consentLinkLength {
		return "", time.Time{}, ErrConsentLinkInvalid
	}
	payload, mac := raw[:24], raw[24:]
	if !hmac.Equal(mac, consentMAC(secret, payload)) {
		return "", time.Time{}, ErrConsentLinkInvalid
	}
	id, err := uuid.FromBytes(payload[:16])
	if err != nil {
		return "", time.Time{}, ErrConsentLinkInvalid
	}
	return id.String(), time.Unix(int64(binary.BigEndian.Uint64(payload[16:])), 0).UTC(), nil
}
