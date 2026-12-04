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

// ErrEmailCodeForeign is an ErrEmailCodeInvalid for a code that is live for
// the address but was asked with another client's binding: a code mailed to the
// person by someone else. It is answered like any wrong code and costs the
// caller nothing, so mailing a person decoy codes never uses up their own tries.
var ErrEmailCodeForeign = fmt.Errorf("%w: code asked with another binding", ErrEmailCodeInvalid)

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

// emailBindingLength is a client's binding: 32 random bytes as unpadded base64url.
const emailBindingLength = 43

// ValidEmailBinding reports the shape of a client binding. A binding is a secret
// the client makes and keeps for the code it asked for; nobody without it can
// try that code.
func ValidEmailBinding(b string) bool {
	if len(b) != emailBindingLength {
		return false
	}
	for i := 0; i < len(b); i++ {
		c := b[i]
		if !(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			return false
		}
	}
	return true
}

// HashEmailBinding is how a binding is stored: keyed by the server secret and
// bound to the address, so a copy of the table yields neither.
func HashEmailBinding(secret, email, binding string) string {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte("email-binding\x00" + NormalizeEmail(email) + "\x00" + binding))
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
