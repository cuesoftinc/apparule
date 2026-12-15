package auth

import (
	"crypto/hmac"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrClientConsentLinkInvalid covers every shop customer consent link this server did not sign: a wrong length, a bad
// encoding, a signature that does not match, or one signed for another purpose (a parent's link or a copy's). The
// caller is never told which.
var ErrClientConsentLinkInvalid = errors.New("client consent link invalid")

const clientConsentPurpose = "client-consent"

// SignClientConsentLink is the token of a shop customer's consent link: the ask's id and its expiry, signed with the
// server secret for this purpose only.
func SignClientConsentLink(secret, askID string, expires time.Time) (string, error) {
	id, err := uuid.Parse(askID)
	if err != nil {
		return "", err
	}
	payload := make([]byte, 24, consentLinkLength)
	copy(payload, id[:])
	binary.BigEndian.PutUint64(payload[16:], uint64(expires.Unix()))
	return base64.RawURLEncoding.EncodeToString(append(payload, linkMAC(clientConsentPurpose, secret, payload)...)), nil
}

// OpenClientConsentLink checks a token's signature and returns the ask's id and the expiry it was signed with. Whether
// it has expired is the caller's check.
func OpenClientConsentLink(secret, token string) (string, time.Time, error) {
	if len(token) > 2*consentLinkLength {
		return "", time.Time{}, ErrClientConsentLinkInvalid
	}
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != consentLinkLength {
		return "", time.Time{}, ErrClientConsentLinkInvalid
	}
	payload, mac := raw[:24], raw[24:]
	if !hmac.Equal(mac, linkMAC(clientConsentPurpose, secret, payload)) {
		return "", time.Time{}, ErrClientConsentLinkInvalid
	}
	id, err := uuid.FromBytes(payload[:16])
	if err != nil {
		return "", time.Time{}, ErrClientConsentLinkInvalid
	}
	return id.String(), time.Unix(int64(binary.BigEndian.Uint64(payload[16:])), 0).UTC(), nil
}
