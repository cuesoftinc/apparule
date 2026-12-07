package router

// parentOpen are the only routes a held account (13 to 17, and no parent or
// guardian has approved it: waiting, declined or expired) may call: what its
// Parent Approval screen needs to show the state, send the link again, keep
// the push that tells it the answer, and delete the account. Signing out is
// outside /api/v1. The parent's own link needs no session. Every other route
// refuses a held account with parent_consent_pending (handler.AwaitingParent);
// TestOnlyTheParentApprovalScreenIsOpenToAHeldAccount locks this list.
var parentOpen = map[string]bool{
	"GET /api/v1/me":                      true,
	"PUT /api/v1/me/age-band":             true,
	"POST /api/v1/me/parent-consent":      true,
	"POST /api/v1/me/deletion":            true,
	"POST /api/v1/me/devices":             true,
	"DELETE /api/v1/me/devices/{token}":   true,
	"GET /api/v1/parent-consent/{token}":  true,
	"POST /api/v1/parent-consent/{token}": true,
}
