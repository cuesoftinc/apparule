package router

import (
	"maps"
	"regexp"
	"slices"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// A held account (13 to 17, not approved) reaches only its Parent Approval
// screen: these routes, and nothing else. Adding a route here opens it to a
// child no parent has approved, so the list is spelled out in full.
func TestOnlyTheParentApprovalScreenIsOpenToAHeldAccount(t *testing.T) {
	want := []string{
		"DELETE /api/v1/me/devices",
		"GET /api/v1/me",
		"GET /api/v1/me/measurement-shares",
		"GET /api/v1/notifications",
		"POST /api/v1/client-consent/decision",
		"POST /api/v1/client-consent/open",
		"POST /api/v1/client-copy/open",
		"POST /api/v1/client-copy/opt-out",
		"POST /api/v1/me/deletion",
		"POST /api/v1/me/devices",
		"POST /api/v1/me/parent-consent",
		"POST /api/v1/notifications/read",
		"POST /api/v1/parent-consent/decision",
		"POST /api/v1/parent-consent/open",
		"PUT /api/v1/me/age-band",
	}
	if got := slices.Sorted(maps.Keys(parentOpen)); !slices.Equal(got, want) {
		t.Fatalf("open to a held account:\n got %v\nwant %v", got, want)
	}
	served := map[string]bool{}
	for _, pattern := range Routes(&handler.Handlers{}) {
		served[pattern] = true
	}
	for pattern := range parentOpen {
		if !served[pattern] {
			t.Errorf("%s is open but not served", pattern)
		}
	}
	if held := len(served) - len(parentOpen); held < 150 {
		t.Fatalf("only %d held routes were read", held)
	}
}

// The load balancer and the web host log every request's raw path, so no
// route may carry a credential there: a token, code, secret or key travels
// in the body (the parent's approval token, a device's push token).
func TestNoRouteCarriesACredentialInItsPath(t *testing.T) {
	wildcard := regexp.MustCompile(`\{([a-z_]+)(\.\.\.)?\}`)
	credential := regexp.MustCompile(`(^|_)(token|code|secret|key|otp|password)(_|$)`)
	read := 0
	for _, pattern := range Routes(&handler.Handlers{}) {
		read++
		for _, m := range wildcard.FindAllStringSubmatch(pattern, -1) {
			if credential.MatchString(m[1]) {
				t.Errorf("%s carries a credential in its path", pattern)
			}
		}
	}
	if read < 150 {
		t.Fatalf("only %d routes were read", read)
	}
}
