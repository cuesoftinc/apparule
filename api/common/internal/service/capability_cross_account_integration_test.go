package service_test

import (
	"net/http"
	"sort"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
)

// The capability table (router/capabilities.go) gates by role; what the caller may touch is decided by the record (engineering.md
// §2). This proves the second half for every capability route that names a record: another designer's id answers 404 not_found,
// the same answer as an id that does not exist, with none of the owner's data in it, never 403 and never the record.

// fixture is one designer's records, one id for each kind a capability route takes.
type fixture struct {
	client, campaign, receipt, post string
}

// crossCase says how a rival calls a capability route on the owner's record: which id fills each placeholder and what body to send.
type crossCase struct {
	id   func(f fixture) string
	body any
}

var (
	ofClient   = func(f fixture) string { return f.client }
	ofCampaign = func(f fixture) string { return f.campaign }
	ofReceipt  = func(f fixture) string { return f.receipt }
	ofPost     = func(f fixture) string { return f.post }
)

// crossAccount holds every designer-capability route with an id in its path. A new such route fails
// TestEveryCapabilityRouteWithAnIdAnswersNotFoundToAnotherAccount until it is added here.
var crossAccount = map[string]crossCase{
	"GET /api/v1/designer/clients/{id}":              {id: ofClient},
	"PATCH /api/v1/designer/clients/{id}":            {id: ofClient, body: map[string]any{"name": "Taken"}},
	"DELETE /api/v1/designer/clients/{id}":           {id: ofClient},
	"POST /api/v1/designer/clients/{id}/share":       {id: ofClient, body: map[string]any{"username": "nobody"}},
	"DELETE /api/v1/designer/clients/{id}/share":     {id: ofClient},
	"POST /api/v1/designer/clients/{id}/copy":        {id: ofClient, body: map[string]any{"channel": "sms", "consent_confirmed": true}},
	"DELETE /api/v1/designer/clients/{id}/copy":      {id: ofClient},
	"POST /api/v1/designer/clients/{id}/consent":     {id: ofClient, body: map[string]any{"measures": []string{"bust"}}},
	"DELETE /api/v1/designer/clients/{id}/consent":   {id: ofClient},
	"PATCH /api/v1/ads/campaigns/{id}":               {id: ofCampaign, body: map[string]any{"name": "Taken"}},
	"POST /api/v1/ads/campaigns/{id}/pay":            {id: ofCampaign},
	"POST /api/v1/ads/campaigns/{id}/submit":         {id: ofCampaign},
	"POST /api/v1/ads/campaigns/{id}/verify-payment": {id: ofCampaign, body: map[string]any{"reference": "adc_cross_account_1"}},
	"GET /api/v1/ads/receipts/{id}":                  {id: ofReceipt},
	"PUT /api/v1/me/wholesale/looks/{post_id}":       {id: ofPost, body: map[string]any{"price_minor": 500000, "currency": "NGN", "min_units": 5}},
	"POST /api/v1/posts/{id}/garment-3d":             {id: ofPost, body: map[string]any{"sketch_id": "00000000-0000-4000-8000-00000000beef"}},
	"PUT /api/v1/posts/{id}/press-early-access":      {id: ofPost, body: map[string]any{"enabled": true}},
	"PUT /api/v1/posts/{id}/hidden":                  {id: ofPost, body: map[string]any{"hidden": true}},
	"PUT /api/v1/posts/{id}/try-on":                  {id: ofPost, body: map[string]any{"enabled": true}},
}

// staffRoutes are the staff capability's routes with an id. A caller who is not staff is refused 403 forbidden by the gate before any
// id is read (router.TestCapabilityMatrix), so no record is looked up and none can be told apart; none takes an account's own record.
var staffRoutes = map[string]bool{
	"POST /api/v1/moderation/ads/{creative_id}/decision":      true,
	"POST /api/v1/moderation/live/{id}/cut":                   true,
	"POST /api/v1/moderation/reports/{id}/action":             true,
	"POST /api/v1/moderation/requests/{id}/resolve":           true,
	"POST /api/v1/moderation/consents/{id}/uphold":            true,
	"POST /api/v1/moderation/consents/{id}/void":              true,
	"PATCH /api/v1/staff/fashion-weeks/{id}":                  true,
	"PUT /api/v1/staff/fashion-weeks/{id}/pictures/{kind}":    true,
	"DELETE /api/v1/staff/fashion-weeks/{id}/pictures/{kind}": true,
	"POST /api/v1/staff/verifications/{kind}/{username}":      true,
}

func TestEveryCapabilityRouteWithAnIdAnswersNotFoundToAnotherAccount(t *testing.T) {
	// Every route in the table with an id is accounted for, and nothing in either list is stale.
	seen := map[string]bool{}
	for _, pattern := range router.Routes(&handler.Handlers{}) {
		if !strings.Contains(pattern, "{") {
			continue
		}
		switch router.CapabilityOf(pattern) {
		case router.Designer:
			seen[pattern] = true
			if _, ok := crossAccount[pattern]; !ok {
				t.Errorf("%s takes an id and needs the designer capability: add it to crossAccount", pattern)
			}
		case router.Staff:
			seen[pattern] = true
			if !staffRoutes[pattern] {
				t.Errorf("%s takes an id and needs the staff capability: add it to staffRoutes", pattern)
			}
		}
	}
	for pattern := range crossAccount {
		if !seen[pattern] {
			t.Errorf("crossAccount lists %s, which is not a designer-capability route with an id", pattern)
		}
	}
	for pattern := range staffRoutes {
		if !seen[pattern] {
			t.Errorf("staffRoutes lists %s, which is not a staff-capability route with an id", pattern)
		}
	}
	if t.Failed() {
		return
	}

	a := adsSetup(t)
	owner, rival := a.designer(t), a.designer(t)
	post := a.post(t, owner, "Boubou")
	paid := a.approved(t, owner, campaignBody(post, map[string]any{"name": "Paid"}))
	ref, amount, cur := a.pay(t, owner, paid)
	a.commerceSettles(t, paid, ref, int64(amount), cur)
	var receipt string
	for _, it := range a.must(t, a.call(t, owner, "GET", "/ads/receipts", nil), 200).Body["items"].([]any) {
		if m := it.(map[string]any); m["campaign_id"] == paid {
			receipt = m["id"].(string)
		}
	}
	reply := a.call(t, owner, "POST", "/designer/clients", map[string]any{"name": "Zainab Bello", "contact": "+234 800 000 0000", "template": "women"})
	if reply.Status != http.StatusCreated {
		t.Fatalf("the owner's client: %d %s", reply.Status, reply.Raw)
	}
	f := fixture{client: reply.str("id"), campaign: paid, receipt: receipt, post: post}
	if f.client == "" || f.receipt == "" {
		t.Fatalf("fixture incomplete: %+v", f)
	}
	missing := fixture{client: "00000000-0000-4000-8000-0000000000c1", campaign: "00000000-0000-4000-8000-0000000000c2",
		receipt: "00000000-0000-4000-8000-0000000000c3", post: "00000000-0000-4000-8000-0000000000c4"}

	patterns := make([]string, 0, len(crossAccount))
	for p := range crossAccount {
		patterns = append(patterns, p)
	}
	sort.Strings(patterns)
	for _, pattern := range patterns {
		c := crossAccount[pattern]
		method, path, _ := strings.Cut(pattern, " ")
		path = strings.TrimPrefix(path, "/api/v1")
		build := func(id string) string {
			p := strings.NewReplacer("{id}", id, "{post_id}", id).Replace(path)
			return p
		}
		theirs := a.call(t, rival, method, build(c.id(f)), c.body)
		none := a.call(t, rival, method, build(c.id(missing)), c.body)
		for name, got := range map[string]adReply{"another designer's record": theirs, "no such record": none} {
			if got.Status != http.StatusNotFound || got.errCode() != "not_found" {
				t.Errorf("%s on %s: %d %s, want 404 not_found", pattern, name, got.Status, got.Raw)
			}
		}
		for _, leak := range []string{"Zainab", "Boubou", "Paid", f.client, f.campaign, f.receipt, f.post} {
			if strings.Contains(string(theirs.Raw), leak) {
				t.Errorf("%s answered the rival with the owner's data (%q): %s", pattern, leak, theirs.Raw)
			}
		}
		if theirs.Status != none.Status || theirs.errCode() != none.errCode() {
			t.Errorf("%s tells another's record from a missing one: %d %s against %d %s", pattern, theirs.Status, theirs.Raw, none.Status, none.Raw)
		}
	}
}
