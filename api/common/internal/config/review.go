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

// ReviewSignUpEnabled reports whether both review sign-up settings are present:
// the feature is off unless REVIEW_SIGNUP_EMAIL and REVIEW_SIGNUP_CODE are set.
func (a Auth) ReviewSignUpEnabled() bool {
	return a.ReviewSignUpEmail != "" && a.ReviewSignUpCode != ""
}

// IsReviewSignUpEmail reports whether a normalized address is exactly the
// review sign-up address, compared in constant time; false when it is off.
func (a Auth) IsReviewSignUpEmail(email string) bool {
	return a.ReviewSignUpEnabled() && subtle.ConstantTimeCompare([]byte(email), []byte(a.ReviewSignUpEmail)) == 1
}

// ReviewSignUpCodeMatches compares a submitted code with the fixed sign-up code
// in constant time; false when the feature is off.
func (a Auth) ReviewSignUpCodeMatches(code string) bool {
	return a.ReviewSignUpEnabled() && subtle.ConstantTimeCompare([]byte(code), []byte(a.ReviewSignUpCode)) == 1
}

// validateReviewSignIn refuses a half-set review sign-in, an address that is not
// one plain address or is on the seed's domain, and a code that is not six
// digits or is a run anyone tries first. It never prints the code.
func (a Auth) validateReviewSignIn() []string {
	return validateFixedCode("REVIEW_SIGNIN", "review sign-in", a.ReviewSignInEmail, a.ReviewSignInCode)
}

// validateReviewSignUp holds the review sign-up to the same rules, and to an
// address of its own: the review account is never the one the recording
// registers and deletes.
func (a Auth) validateReviewSignUp() []string {
	out := validateFixedCode("REVIEW_SIGNUP", "review sign-up", a.ReviewSignUpEmail, a.ReviewSignUpCode)
	if a.ReviewSignUpEmail != "" && a.ReviewSignUpEmail == a.ReviewSignInEmail {
		out = append(out, "REVIEW_SIGNUP_EMAIL (not REVIEW_SIGNIN_EMAIL: the sign-up account is deleted at the end of each recording)")
	}
	return out
}

// validateFixedCode checks one address and its fixed code, named by prefix
// (PREFIX_EMAIL, PREFIX_CODE). It never prints the code.
func validateFixedCode(prefix, what, email, code string) []string {
	if email == "" && code == "" {
		return nil
	}
	if email == "" || code == "" {
		return []string{prefix + "_EMAIL and " + prefix + "_CODE (set both, or neither to leave the " + what + " off)"}
	}
	var out []string
	if addr, err := mail.ParseAddress(email); err != nil || addr.Address != email || addr.Name != "" ||
		!strings.Contains(email[strings.LastIndex(email, "@"):], ".") {
		out = append(out, prefix+"_EMAIL (one plain email address)")
	} else if strings.HasSuffix(email, "@"+reviewSeedDomain) {
		out = append(out, prefix+"_EMAIL (not on "+reviewSeedDomain+", the seed's domain, whose accounts cannot sign in)")
	}
	switch {
	case len(code) != ReviewSignInCodeDigits || strings.Trim(code, "0123456789") != "":
		out = append(out, fmt.Sprintf("%s_CODE (exactly %d digits)", prefix, ReviewSignInCodeDigits))
	case weakReviewCode(code):
		out = append(out, prefix+"_CODE (not one digit repeated or a run of digits up or down: those are guessed first)")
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

// TestDesignerEnabled reports whether the test designer sign-in is on: both settings present and the service not
// production. Production refuses a fixed code for this account whatever the settings hold.
func (a Auth) TestDesignerEnabled() bool {
	return !a.Production && a.TestDesignerEmail != "" && a.TestDesignerCode != ""
}

// IsTestDesignerEmail reports whether a normalized address is the test designer address, compared in constant time;
// false when the feature is off.
func (a Auth) IsTestDesignerEmail(email string) bool {
	return a.TestDesignerEnabled() && subtle.ConstantTimeCompare([]byte(email), []byte(a.TestDesignerEmail)) == 1
}

// TestDesignerCodeMatches compares a submitted code with the fixed test designer code in constant time; false when
// the feature is off.
func (a Auth) TestDesignerCodeMatches(code string) bool {
	return a.TestDesignerEnabled() && subtle.ConstantTimeCompare([]byte(code), []byte(a.TestDesignerCode)) == 1
}

// validateTestDesigner holds the test designer to the review rules, and to an address of its own: neither the
// review sign-in's nor the review sign-up's. In production a set value is a start-up refusal, not a quiet no-op:
// production holds both names empty.
func (a Auth) validateTestDesigner() []string {
	if a.Production && (a.TestDesignerEmail != "" || a.TestDesignerCode != "") {
		return []string{"TEST_DESIGNER_SIGNIN_EMAIL and TEST_DESIGNER_SIGNIN_CODE (empty in production: a fixed code never signs in there)"}
	}
	out := validateFixedCode("TEST_DESIGNER_SIGNIN", "test designer sign-in", a.TestDesignerEmail, a.TestDesignerCode)
	if a.TestDesignerEmail != "" && (a.TestDesignerEmail == a.ReviewSignInEmail || a.TestDesignerEmail == a.ReviewSignUpEmail) {
		out = append(out, "TEST_DESIGNER_SIGNIN_EMAIL (not the review sign-in or sign-up address: the test designer is not part of App Review)")
	}
	return out
}
