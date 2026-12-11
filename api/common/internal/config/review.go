package config

import (
	"crypto/subtle"
	"fmt"
	"net/mail"
	"strings"
)

// ReviewSignInCodeDigits is the length of the fixed review code: the length of
// every emailed code, so it goes through the same screen.
const ReviewSignInCodeDigits = 6

// reviewSeedDomain is the seed's reserved domain (localseed.EmailDomain): its
// accounts are inert, so the review address may not be on it.
const reviewSeedDomain = "apparule.test"

// ReviewSignInEnabled reports whether both review settings are present: the
// feature is off unless REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE are set.
func (a Auth) ReviewSignInEnabled() bool {
	return a.ReviewSignInEmail != "" && a.ReviewSignInCode != ""
}

// IsReviewSignInEmail reports whether a normalized address is the review
// address, compared in constant time; false when the feature is off.
func (a Auth) IsReviewSignInEmail(email string) bool {
	return a.ReviewSignInEnabled() && subtle.ConstantTimeCompare([]byte(email), []byte(a.ReviewSignInEmail)) == 1
}

// ReviewRequestCaps are the review address's request caps in an hour and in a day.
func (a Auth) ReviewRequestCaps() (hour, day int) {
	hour, day = a.EmailCodeReviewHour, a.EmailCodeReviewDay
	if hour < 1 {
		hour = 10
	}
	if day < 1 {
		day = 30
	}
	return hour, day
}

// ReviewFailureLimit is how many wrong guesses at the review address in 24 hours switch the fixed code off.
func (a Auth) ReviewFailureLimit() int {
	if a.ReviewSignInFailureLimit < 1 {
		return 10
	}
	return a.ReviewSignInFailureLimit
}

// ReviewSignInCodeMatches compares a submitted code with the fixed review code
// in constant time; false when the feature is off.
func (a Auth) ReviewSignInCodeMatches(code string) bool {
	return a.ReviewSignInEnabled() && subtle.ConstantTimeCompare([]byte(code), []byte(a.ReviewSignInCode)) == 1
}

// validateReviewSignIn refuses a half-set review sign-in, an address that is not
// one plain address or is on the seed's domain, and a code that is not six
// digits or is a run anyone tries first. It never prints the code.
func (a Auth) validateReviewSignIn() []string {
	if a.ReviewSignInEmail == "" && a.ReviewSignInCode == "" {
		return nil
	}
	if a.ReviewSignInEmail == "" || a.ReviewSignInCode == "" {
		return []string{"REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE (set both, or neither to leave the review sign-in off)"}
	}
	var out []string
	if addr, err := mail.ParseAddress(a.ReviewSignInEmail); err != nil || addr.Address != a.ReviewSignInEmail || addr.Name != "" ||
		!strings.Contains(a.ReviewSignInEmail[strings.LastIndex(a.ReviewSignInEmail, "@"):], ".") {
		out = append(out, "REVIEW_SIGNIN_EMAIL (one plain email address)")
	} else if strings.HasSuffix(a.ReviewSignInEmail, "@"+reviewSeedDomain) {
		out = append(out, "REVIEW_SIGNIN_EMAIL (not on "+reviewSeedDomain+", the seed's domain, whose accounts cannot sign in)")
	}
	switch {
	case len(a.ReviewSignInCode) != ReviewSignInCodeDigits || strings.Trim(a.ReviewSignInCode, "0123456789") != "":
		out = append(out, fmt.Sprintf("REVIEW_SIGNIN_CODE (exactly %d digits)", ReviewSignInCodeDigits))
	case weakReviewCode(a.ReviewSignInCode):
		out = append(out, "REVIEW_SIGNIN_CODE (not one digit repeated or a run of digits up or down: those are guessed first)")
	}
	return out
}

// weakReviewCode reports a code of one repeated digit or a run up or down.
func weakReviewCode(code string) bool {
	same, up, down := true, true, true
	for i := 1; i < len(code); i++ {
		d := int(code[i]) - int(code[i-1])
		same, up, down = same && d == 0, up && (d == 1 || d == -9), down && (d == -1 || d == 9)
	}
	return same || up || down
}
