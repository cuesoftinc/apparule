package auth

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math/big"
	"net/mail"
	"strings"
)

// ErrEmailCodeInvalid covers every code that cannot sign in: unknown, wrong,
// expired, used, or out of attempts. The cause is never told to the caller.
var ErrEmailCodeInvalid = errors.New("email code invalid")

// NewEmailCode is a uniformly random 6-digit code.
func NewEmailCode() (string, error) {
	n, err := rand.Int(rand.Reader, big.NewInt(1_000_000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", n.Int64()), nil
}

// HashEmailCode is how a code is stored: an HMAC keyed by the server secret and
// bound to the address, since six digits alone fall to a stolen table.
func HashEmailCode(secret, email, code string) string {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte("email-code\x00" + NormalizeEmail(email) + "\x00" + code))
	return hex.EncodeToString(m.Sum(nil))
}

// EmailCodeMatches compares a submitted code against a stored hash.
func EmailCodeMatches(secret, email, code, storedHash string) bool {
	return hmac.Equal([]byte(HashEmailCode(secret, email, code)), []byte(storedHash))
}

// NormalizeEmail trims and lower-cases an address.
func NormalizeEmail(email string) string { return strings.ToLower(strings.TrimSpace(email)) }

// ValidEmail reports a plain address (no display name) of sane length.
func ValidEmail(email string) bool {
	if len(email) == 0 || len(email) > 254 {
		return false
	}
	a, err := mail.ParseAddress(email)
	return err == nil && a.Address == email && a.Name == "" && strings.Contains(email[strings.LastIndex(email, "@"):], ".")
}

// IsCodeShape reports exactly six ASCII digits.
func IsCodeShape(code string) bool {
	if len(code) != 6 {
		return false
	}
	for i := 0; i < len(code); i++ {
		if code[i] < '0' || code[i] > '9' {
			return false
		}
	}
	return true
}
