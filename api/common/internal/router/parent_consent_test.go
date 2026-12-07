package router

import (
	"maps"
	"slices"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// A held account (13 to 17, not approved) reaches only its Parent Approval
// screen: these routes, and nothing else. Adding a route here opens it to a
// child no parent has approved, so the list is spelled out in full.
func TestOnlyTheParentApprovalScreenIsOpenToAHeldAccount(t *testing.T) {
	want := []string{
		"DELETE /api/v1/me/devices/{token}",
		"GET /api/v1/me",
		"GET /api/v1/parent-consent/{token}",
		"POST /api/v1/me/deletion",
		"POST /api/v1/me/devices",
		"POST /api/v1/me/parent-consent",
		"POST /api/v1/parent-consent/{token}",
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
