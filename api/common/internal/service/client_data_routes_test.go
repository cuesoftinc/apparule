package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
)

// A shop client who was asked for consent, and has not agreed, is not measured, corrected, exported or sent anything
// (#406). Every route that reaches a client's sessions or copies is listed here, either as gated, which this test calls
// while the answer is pending and again once the link has run out and expects 409 client_consent_required, or as open with
// the reason it may stay open. A new route under /designer/clients/{id} or /sessions/{id} fails
// TestEveryClientDataRouteIsListed until it is placed in one of the two lists, which is the prompt to gate it with
// holdClientConsent or holdClientSession.

type clientCall struct {
	method, path string
	body         any
}

// ids of the three sessions the test saves for the client, filled in before the calls.
type clientSessions struct{ complete, pending, failedQC string }

var gatedClientRoutes = map[string]func(client string, s clientSessions) clientCall{
	"POST /api/v1/designer/clients/{id}/sessions": func(c string, _ clientSessions) clientCall {
		return clientCall{"POST", "/api/v1/designer/clients/" + c + "/sessions", map[string]any{"method": "manual",
			"measurements": []any{map[string]any{"name": "bust", "value_cm": 88}}}}
	},
	"POST /api/v1/designer/clients/{id}/copy": func(c string, _ clientSessions) clientCall {
		return clientCall{"POST", "/api/v1/designer/clients/" + c + "/copy", map[string]any{"consent_confirmed": true}}
	},
	"POST /api/v1/sessions/{id}/save": func(_ string, s clientSessions) clientCall {
		return clientCall{"POST", "/api/v1/sessions/" + s.pending + "/save", nil}
	},
	"POST /api/v1/sessions/{id}/poses/{pose}/ticket": func(_ string, s clientSessions) clientCall {
		return clientCall{"POST", "/api/v1/sessions/" + s.failedQC + "/poses/front/ticket", nil}
	},
	"PATCH /api/v1/sessions/{id}/measurements": func(_ string, s clientSessions) clientCall {
		return clientCall{"PATCH", "/api/v1/sessions/" + s.complete + "/measurements", map[string]any{"measurements": []any{map[string]any{"name": "bust", "value_cm": 90}}}}
	},
	"POST /api/v1/sessions/{id}/exports": func(_ string, s clientSessions) clientCall {
		return clientCall{"POST", "/api/v1/sessions/" + s.complete + "/exports", map[string]any{"format": "csv"}}
	},
}

// openClientRoutes may be called whatever the client answered: they keep the entry, show the designer what they hold, end
// what they hold, or manage the consent itself.
var openClientRoutes = map[string]string{
	"GET /api/v1/designer/clients/{id}":            "reads the designer's own record, which the designer can end; shows no sessions while the agreement is suspended",
	"PATCH /api/v1/designer/clients/{id}":          "edits the entry's name, contact and notes, not measurements",
	"DELETE /api/v1/designer/clients/{id}":         "erases the entry and what it holds",
	"POST /api/v1/designer/clients/{id}/share":     "an account-linked client consents in the app, not by link",
	"DELETE /api/v1/designer/clients/{id}/share":   "ends a share",
	"DELETE /api/v1/designer/clients/{id}/copy":    "ends copies already sent",
	"POST /api/v1/designer/clients/{id}/consent":   "asks for consent",
	"DELETE /api/v1/designer/clients/{id}/consent": "cancels an ask",
	"GET /api/v1/sessions/{id}":                    "reads the designer's own record, which the designer can end; refused while the agreement is suspended (holdClientRead)",
	"DELETE /api/v1/sessions/{id}":                 "erases a session",
}

func isClientDataRoute(pattern string) bool {
	path := pattern[strings.Index(pattern, " ")+1:]
	return strings.HasPrefix(path, "/api/v1/designer/clients/{id}") || strings.HasPrefix(path, "/api/v1/sessions/{id}")
}

func TestEveryClientDataRouteIsListed(t *testing.T) {
	seen := map[string]bool{}
	for _, pattern := range router.Routes(&handler.Handlers{}) {
		if !isClientDataRoute(pattern) {
			continue
		}
		seen[pattern] = true
		_, gated := gatedClientRoutes[pattern]
		_, open := openClientRoutes[pattern]
		if !gated && !open {
			t.Errorf("%s reaches a client's data: gate it with holdClientConsent or holdClientSession and add it to gatedClientRoutes, or add it to openClientRoutes with the reason", pattern)
		}
		if gated && open {
			t.Errorf("%s is listed as both gated and open", pattern)
		}
	}
	for pattern := range gatedClientRoutes {
		if !seen[pattern] {
			t.Errorf("gatedClientRoutes lists %s, which is not a route", pattern)
		}
	}
	for pattern := range openClientRoutes {
		if !seen[pattern] {
			t.Errorf("openClientRoutes lists %s, which is not a route", pattern)
		}
	}
}

func TestClientDataRoutesAreGatedByConsent(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	var ss clientSessions
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		insert := func(status string, out *string) error {
			return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
				SELECT workspace_id, id, 'mediapipe_2d_v2', $2, 'women', 1 FROM customer WHERE id = $1 RETURNING id`, id, status).Scan(out)
		}
		for status, out := range map[string]*string{"complete": &ss.complete, "pending_save": &ss.pending, "failed_qc": &ss.failedQC} {
			if err := insert(status, out); err != nil {
				return err
			}
		}
		_, err := tx.Exec(ctx, `INSERT INTO measurement (session_id, workspace_id, name, value_cm, source, position)
			SELECT $1, workspace_id, 'bust', 90, 'pipeline', 0 FROM measurement_session WHERE id = $1`, ss.complete)
		return err
	})

	e.askConsent(t, ada, id)
	for _, state := range []string{"pending", "expired"} {
		for pattern, build := range gatedClientRoutes {
			c := build(id, ss)
			r := e.call(t, ada, c.method, c.path, c.body)
			if r.Status != 409 || r.errCode(t) != "client_consent_required" {
				t.Errorf("%s while %s: %d %s", pattern, state, r.Status, r.Raw)
			}
		}
		e.clock.advance(8 * 24 * time.Hour)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, id); n != 3 {
		t.Errorf("a refused call changed the sessions: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM session_export`); n != 0 {
		t.Errorf("a refused call stored an export: %d", n)
	}
}

// An agreement suspended for staff review counts as no consent: the gated routes refuse while it is suspended, and the
// reads that show what is held are refused too.
func TestClientDataRoutesAreGatedWhileAnAgreementIsSuspended(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	var ss clientSessions
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		insert := func(status string, out *string) error {
			return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
				SELECT workspace_id, id, 'mediapipe_2d_v2', $2, 'women', 1 FROM customer WHERE id = $1 RETURNING id`, id, status).Scan(out)
		}
		for status, out := range map[string]*string{"complete": &ss.complete, "pending_save": &ss.pending, "failed_qc": &ss.failedQC} {
			if err := insert(status, out); err != nil {
				return err
			}
		}
		return nil
	})
	e.answer(t, e.askConsent(t, ada, id), "agree")
	e.exec(t, `UPDATE client_consent SET suspended_at = now() WHERE customer_id = $1`, id)
	for pattern, build := range gatedClientRoutes {
		c := build(id, ss)
		r := e.call(t, ada, c.method, c.path, c.body)
		if r.Status != 409 || r.errCode(t) != "client_consent_required" {
			t.Errorf("%s while suspended: %d %s", pattern, r.Status, r.Raw)
		}
	}
	e.clock.advance(3 * time.Minute)
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/consent", map[string]any{"measures": []string{"bust"}}); r.Status != 409 || r.errCode(t) != "consent_under_review" {
		t.Errorf("asking again while suspended: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "GET", "/api/v1/sessions/"+ss.complete, nil); r.Status != 409 {
		t.Errorf("reading a session while suspended: %d %s", r.Status, r.Raw)
	}
	if s, _ := e.call(t, ada, "GET", "/api/v1/designer/clients/"+id, nil).json(t)["sessions"].([]any); len(s) != 0 {
		t.Errorf("the client's sessions are shown while suspended: %d", len(s))
	}
}
