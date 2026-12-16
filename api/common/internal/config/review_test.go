package config

import (
	"go/ast"
	"go/parser"
	"go/token"
	"strings"
	"testing"
)

const (
	reviewAddr = "appreview@cuesoft.io"
	reviewCode = "271828"
)

func loadForReview(t *testing.T, email, code string) *Config {
	t.Helper()
	for k, v := range map[string]string{
		"DATABASE_URL": "postgres://x", "KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p",
		"UPLOAD_TICKET_PRIVATE_KEY": "k1:" + strings.Repeat("A", 43),
		"REVIEW_SIGNIN_EMAIL":       email, "REVIEW_SIGNIN_CODE": code,
	} {
		t.Setenv(k, v)
	}
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	return c
}

// The review sign-in is absent by default: without both settings no address is
// the review address and no code is the review code, not even an empty one.
func TestReviewSignInIsOffUnlessBothSettingsArePresent(t *testing.T) {
	for name, set := range map[string][2]string{
		"neither":      {"", ""},
		"address only": {reviewAddr, ""},
		"code only":    {"", reviewCode},
	} {
		a := loadForReview(t, set[0], set[1]).Auth
		if a.ReviewSignInEnabled() || a.IsReviewSignInEmail(reviewAddr) || a.IsReviewSignInEmail("") ||
			a.ReviewSignInCodeMatches(reviewCode) || a.ReviewSignInCodeMatches("") {
			t.Errorf("%s: the review sign-in is on", name)
		}
	}
	if !loadForReview(t, reviewAddr, reviewCode).Auth.ReviewSignInEnabled() {
		t.Fatal("both settings present and the review sign-in is off")
	}
}

// A half-set review sign-in stops the server from starting, as does a bad
// address or code; the refusal never prints the code.
func TestRequireAuthRefusesAHalfSetOrBadReviewSignIn(t *testing.T) {
	cases := []struct {
		name, email, code, want string
	}{
		{"address only", reviewAddr, "", "set both"},
		{"code only", "", reviewCode, "set both"},
		{"not an address", "appreview", reviewCode, "one plain email address"},
		{"no dot in the domain", "appreview@cuesoft", reviewCode, "one plain email address"},
		{"display name", "Review <appreview@cuesoft.io>", reviewCode, "one plain email address"},
		{"two addresses", "a@cuesoft.io,b@cuesoft.io", reviewCode, "one plain email address"},
		{"the seed's domain", "review@apparule.test", reviewCode, "apparule.test"},
		{"five digits", reviewAddr, "27182", "exactly 6 digits"},
		{"seven digits", reviewAddr, "2718281", "exactly 6 digits"},
		{"a letter", reviewAddr, "27182a", "exactly 6 digits"},
		{"non-ASCII digits", reviewAddr, "٢٧١٨٢٨", "exactly 6 digits"},
		{"one digit", reviewAddr, "777777", "guessed first"},
		{"a run up", reviewAddr, "123456", "guessed first"},
		{"a run up through nine", reviewAddr, "789012", "guessed first"},
		{"a run down", reviewAddr, "654321", "guessed first"},
		{"zeros", reviewAddr, "000000", "guessed first"},
	}
	for _, tt := range cases {
		t.Run(tt.name, func(t *testing.T) {
			c := validAuth()
			c.Auth.ReviewSignInEmail, c.Auth.ReviewSignInCode = tt.email, tt.code
			err := c.RequireAuth()
			if err == nil || !strings.Contains(err.Error(), "REVIEW_SIGNIN") || !strings.Contains(err.Error(), tt.want) {
				t.Fatalf("RequireAuth = %v, want it to name %q", err, tt.want)
			}
			if tt.code != "" && strings.Contains(err.Error(), tt.code) {
				t.Fatalf("the refusal prints the code: %v", err)
			}
		})
	}
	c := validAuth()
	c.Auth.ReviewSignInEmail, c.Auth.ReviewSignInCode = reviewAddr, reviewCode
	if err := c.RequireAuth(); err != nil {
		t.Fatalf("a good review sign-in is refused: %v", err)
	}
}

// One address and one code: the address is read in lower case without its
// spaces, and only exactly that address and that code match.
func TestReviewSignInMatchesOnlyItsAddressAndCode(t *testing.T) {
	a := loadForReview(t, "  AppReview@Cuesoft.IO ", " "+reviewCode+" ").Auth
	if a.ReviewSignInEmail != reviewAddr || a.ReviewSignInCode != reviewCode {
		t.Fatalf("read as %q / %d characters", a.ReviewSignInEmail, len(a.ReviewSignInCode))
	}
	if !a.IsReviewSignInEmail(reviewAddr) || !a.ReviewSignInCodeMatches(reviewCode) {
		t.Fatal("the review address or code does not match itself")
	}
	for _, other := range []string{"appreview@cuesoft.io.", "appreview@cuesoft.com", "xappreview@cuesoft.io", "appreview@cuesoft.i", ""} {
		if a.IsReviewSignInEmail(other) {
			t.Errorf("%q is taken for the review address", other)
		}
	}
	for _, other := range []string{"271829", "27182", "2718280", "", " 271828"} {
		if a.ReviewSignInCodeMatches(other) {
			t.Errorf("%q is taken for the review code", other)
		}
	}
}

// The code and the address are compared in constant time: the two matchers call
// subtle.ConstantTimeCompare and compare nothing with == or !=.
func TestReviewSignInComparesInConstantTime(t *testing.T) {
	fset := token.NewFileSet()
	f, err := parser.ParseFile(fset, "review.go", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, d := range f.Decls {
		fn, ok := d.(*ast.FuncDecl)
		if !ok || (fn.Name.Name != "ReviewSignInCodeMatches" && fn.Name.Name != "IsReviewSignInEmail") {
			continue
		}
		constant := false
		ast.Inspect(fn.Body, func(n ast.Node) bool {
			switch n := n.(type) {
			case *ast.CallExpr:
				constant = constant || isConstantTimeCompare(n)
			case *ast.BinaryExpr:
				if c, ok := n.X.(*ast.CallExpr); (n.Op == token.EQL || n.Op == token.NEQ) && (!ok || !isConstantTimeCompare(c)) {
					t.Errorf("%s compares with %s at %s", fn.Name.Name, n.Op, fset.Position(n.Pos()))
				}
			}
			return true
		})
		if !constant {
			t.Errorf("%s does not use subtle.ConstantTimeCompare", fn.Name.Name)
		}
		seen[fn.Name.Name] = true
	}
	if len(seen) != 2 {
		t.Fatalf("found %d of the 2 matchers", len(seen))
	}
}

func isConstantTimeCompare(c *ast.CallExpr) bool {
	sel, ok := c.Fun.(*ast.SelectorExpr)
	if !ok {
		return false
	}
	x, ok := sel.X.(*ast.Ident)
	return ok && x.Name == "subtle" && sel.Sel.Name == "ConstantTimeCompare"
}

// The review sign-up takes the review sign-in's rules under its own names, and
// an address of its own: the recording deletes the sign-up account.
func TestRequireAuthHoldsTheReviewSignUpToTheSameRules(t *testing.T) {
	for _, tt := range []struct{ name, email, code, want string }{
		{"address only", "signup@cuesoft.io", "", "REVIEW_SIGNUP_EMAIL and REVIEW_SIGNUP_CODE"},
		{"a run up", "signup@cuesoft.io", "123456", "REVIEW_SIGNUP_CODE"},
		{"the review address", reviewAddr, "314159", "not REVIEW_SIGNIN_EMAIL"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			c := validAuth()
			c.Auth.ReviewSignInEmail, c.Auth.ReviewSignInCode = reviewAddr, reviewCode
			c.Auth.ReviewSignUpEmail, c.Auth.ReviewSignUpCode = tt.email, tt.code
			if err := c.RequireAuth(); err == nil || !strings.Contains(err.Error(), tt.want) || (tt.code != "" && strings.Contains(err.Error(), tt.code)) {
				t.Fatalf("RequireAuth = %v, want it to name %q and not print the code", err, tt.want)
			}
		})
	}
	c := validAuth()
	c.Auth.ReviewSignUpEmail, c.Auth.ReviewSignUpCode = "signup@cuesoft.io", "314159"
	if err := c.RequireAuth(); err != nil {
		t.Fatalf("a good review sign-up is refused: %v", err)
	}
	if !c.Auth.IsReviewSignUpEmail("signup@cuesoft.io") || c.Auth.IsReviewSignUpEmail("xsignup@cuesoft.io") || !c.Auth.ReviewSignUpCodeMatches("314159") {
		t.Fatal("the sign-up address or code does not match exactly")
	}
}

// The test designer sign-in is refused in production and never shares the review addresses.
func TestTestDesignerIsRefusedInProductionAndNeedsItsOwnAddress(t *testing.T) {
	a := Auth{TestDesignerEmail: "td@cuesoft.io", TestDesignerCode: "161803"}
	if !a.TestDesignerEnabled() || len(a.validateTestDesigner()) != 0 {
		t.Fatal("a good pair is not on")
	}
	a.Production = true
	if a.TestDesignerEnabled() || a.IsTestDesignerEmail("td@cuesoft.io") || a.TestDesignerCodeMatches("161803") || len(a.validateTestDesigner()) == 0 {
		t.Fatal("production took the test designer")
	}
	a = Auth{TestDesignerEmail: "td@cuesoft.io", TestDesignerCode: "161803", ReviewSignInEmail: "td@cuesoft.io"}
	if len(a.validateTestDesigner()) == 0 {
		t.Fatal("the review address was taken as the test designer's")
	}
}
