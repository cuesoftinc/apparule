package auth

import (
	"crypto/hmac"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrCopyLinkInvalid covers every client copy link this server did not sign: a wrong length, a bad encoding or a
// signature that does not match. The caller is never told which.
var ErrCopyLinkInvalid = errors.New("client copy link invalid")

// SignCopyLink is the token of a client copy's link: the copy id and its expiry, signed with the server secret.
func SignCopyLink(secret, copyID string, expires time.Time) (string, error) {
	id, err := uuid.Parse(copyID)
	if err != nil {
		return "", err
	}
	payload := make([]byte, 24, consentLinkLength)
	copy(payload, id[:])
	binary.BigEndian.PutUint64(payload[16:], uint64(expires.Unix()))
	return base64.RawURLEncoding.EncodeToString(append(payload, linkMAC("client-copy", secret, payload)...)), nil
}

// OpenCopyLink checks a token's signature and returns the copy id and the expiry it was signed with. Whether it has
// expired is the caller's check.
func OpenCopyLink(secret, token string) (string, time.Time, error) {
	if len(token) > 2*consentLinkLength {
		return "", time.Time{}, ErrCopyLinkInvalid
	}
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != consentLinkLength {
		return "", time.Time{}, ErrCopyLinkInvalid
	}
	payload, mac := raw[:24], raw[24:]
	if !hmac.Equal(mac, linkMAC("client-copy", secret, payload)) {
		return "", time.Time{}, ErrCopyLinkInvalid
	}
	id, err := uuid.FromBytes(payload[:16])
	if err != nil {
		return "", time.Time{}, ErrCopyLinkInvalid
	}
	return id.String(), time.Unix(int64(binary.BigEndian.Uint64(payload[16:])), 0).UTC(), nil
}
