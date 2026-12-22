// Command stripeemulator is Stripe's hosted Checkout, its session read and its
// refunds for the local stack, where no Stripe key exists (compose only). A
// session is made with a Bearer sk_test_ key; its page takes a test card,
// marks the session paid and posts the same signed checkout.session.completed
// webhook Stripe sends. Point STRIPE_API_BASE at it; with a real sk_test_ key
// and no STRIPE_API_BASE the stack talks to Stripe itself.
package main

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"html"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
)

type session struct {
	ID, Reference, Currency, Email, Name, PaymentIntent string
	Amount                                              int64
	Paid                                                bool
}

type emulator struct {
	mu       sync.Mutex
	sessions map[string]*session
	refunds  map[string]string
	made     []map[string]any
	public   string
	hook     string
	secret   string
}

func token(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func (e *emulator) authorised(r *http.Request) bool {
	return strings.HasPrefix(r.Header.Get("Authorization"), "Bearer sk_test_")
}

func (s *session) json() map[string]any {
	status, pay := "open", "unpaid"
	if s.Paid {
		status, pay = "complete", "paid"
	}
	return map[string]any{"id": s.ID, "object": "checkout.session", "status": status, "payment_status": pay, "amount_total": s.Amount,
		"currency": s.Currency, "client_reference_id": s.Reference, "payment_intent": s.PaymentIntent, "livemode": false}
}

func (e *emulator) create(w http.ResponseWriter, r *http.Request) {
	if !e.authorised(r) {
		http.Error(w, `{"error":{"message":"Invalid API Key provided"}}`, http.StatusUnauthorized)
		return
	}
	if err := r.ParseForm(); err != nil {
		http.Error(w, `{"error":{"message":"bad form"}}`, http.StatusBadRequest)
		return
	}
	amount, _ := strconv.ParseInt(r.Form.Get("line_items[0][price_data][unit_amount]"), 10, 64)
	if amount < 1 || r.Form.Get("client_reference_id") == "" {
		http.Error(w, `{"error":{"message":"missing amount or reference"}}`, http.StatusBadRequest)
		return
	}
	s := &session{ID: "cs_test_" + token(12), Reference: r.Form.Get("client_reference_id"), Amount: amount, Currency: r.Form.Get("line_items[0][price_data][currency]"),
		Email: r.Form.Get("customer_email"), Name: r.Form.Get("line_items[0][price_data][product_data][name]"), PaymentIntent: "pi_" + token(12)}
	e.mu.Lock()
	e.sessions[s.ID] = s
	e.mu.Unlock()
	out := s.json()
	out["url"] = e.public + "/pay/" + s.ID
	writeJSON(w, out)
}

func (e *emulator) read(w http.ResponseWriter, r *http.Request) {
	if !e.authorised(r) {
		http.Error(w, `{"error":{"message":"Invalid API Key provided"}}`, http.StatusUnauthorized)
		return
	}
	e.mu.Lock()
	s := e.sessions[r.PathValue("id")]
	e.mu.Unlock()
	if s == nil {
		http.Error(w, `{"error":{"message":"No such checkout.session"}}`, http.StatusNotFound)
		return
	}
	writeJSON(w, s.json())
}

func (e *emulator) refund(w http.ResponseWriter, r *http.Request) {
	if !e.authorised(r) {
		http.Error(w, `{"error":{"message":"Invalid API Key provided"}}`, http.StatusUnauthorized)
		return
	}
	_ = r.ParseForm()
	key := r.Header.Get("Idempotency-Key")
	amount, _ := strconv.ParseInt(r.Form.Get("amount"), 10, 64)
	e.mu.Lock()
	id, seen := e.refunds[key]
	if !seen {
		id = "re_" + token(10)
		if key != "" {
			e.refunds[key] = id
		}
		e.made = append(e.made, map[string]any{"id": id, "object": "refund", "status": "succeeded", "amount": amount,
			"payment_intent": r.Form.Get("payment_intent"), "metadata": map[string]any{"apparule_key": r.Form.Get("metadata[apparule_key]")}})
	}
	e.mu.Unlock()
	slog.Info("refund", "payment_intent", r.Form.Get("payment_intent"), "amount", r.Form.Get("amount"), "id", id)
	writeJSON(w, map[string]any{"id": id, "object": "refund", "status": "succeeded", "amount": amount})
}

// listRefunds answers GET /v1/refunds?payment_intent=…, which commerce reads
// before it refunds; one page holds them all.
func (e *emulator) listRefunds(w http.ResponseWriter, r *http.Request) {
	if !e.authorised(r) {
		http.Error(w, `{"error":{"message":"Invalid API Key provided"}}`, http.StatusUnauthorized)
		return
	}
	pi := r.URL.Query().Get("payment_intent")
	e.mu.Lock()
	out := []map[string]any{}
	for _, rf := range e.made {
		if pi == "" || rf["payment_intent"] == pi {
			out = append(out, rf)
		}
	}
	e.mu.Unlock()
	writeJSON(w, map[string]any{"object": "list", "data": out, "has_more": false})
}

// listTransfers answers GET /v1/transfers: the emulator makes no transfers.
func (e *emulator) listTransfers(w http.ResponseWriter, r *http.Request) {
	if !e.authorised(r) {
		http.Error(w, `{"error":{"message":"Invalid API Key provided"}}`, http.StatusUnauthorized)
		return
	}
	writeJSON(w, map[string]any{"object": "list", "data": []any{}, "has_more": false})
}

func (e *emulator) page(w http.ResponseWriter, r *http.Request) {
	e.mu.Lock()
	s := e.sessions[r.PathValue("id")]
	e.mu.Unlock()
	if s == nil {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	price := currency.Format(s.Amount, strings.ToUpper(s.Currency))
	body := fmt.Sprintf(`<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>Pay</title>
<body style="font:17px -apple-system,system-ui;margin:0;padding:32px 24px;background:#f6f6fb;color:#1b1b2f">
<p style="color:#6b6b80;margin:0 0 4px">Stripe test mode (local emulator)</p>
<h2 style="margin:0 0 4px">%s</h2><p style="margin:0 0 24px;color:#6b6b80">%s</p>
<p style="font-size:34px;margin:0 0 24px"><b>%s</b></p>`, html.EscapeString(s.Name), html.EscapeString(s.Email), html.EscapeString(price))
	if s.Paid {
		body += `<p style="padding:16px;border-radius:12px;background:#e3f6ec;color:#1b6b45"><b>Payment received.</b> Go back to Apparule.</p>`
	} else {
		body += fmt.Sprintf(`<form method=post action="/pay/%s"><p style="padding:14px;border-radius:12px;background:#fff;border:1px solid #ddd">Test card 4242 4242 4242 4242 · 12/34 · 123</p>
<button style="width:100%%;padding:16px;border:0;border-radius:14px;background:#6c5ce7;color:#fff;font:600 17px -apple-system">Pay with test card</button></form>`, s.ID)
	}
	_, _ = w.Write([]byte(body))
}

func (e *emulator) pay(w http.ResponseWriter, r *http.Request) {
	e.mu.Lock()
	s := e.sessions[r.PathValue("id")]
	if s != nil {
		s.Paid = true
	}
	e.mu.Unlock()
	if s == nil {
		http.NotFound(w, r)
		return
	}
	go e.deliver(s)
	http.Redirect(w, r, "/pay/"+s.ID, http.StatusSeeOther)
}

// deliver posts the signed webhook, retrying while common starts.
func (e *emulator) deliver(s *session) {
	evt, _ := json.Marshal(map[string]any{"id": "evt_" + token(8), "type": "checkout.session.completed", "data": map[string]any{"object": s.json()}})
	for attempt := 0; attempt < 5; attempt++ {
		ts := strconv.FormatInt(time.Now().Unix(), 10)
		mac := hmac.New(sha256.New, []byte(e.secret))
		mac.Write([]byte(ts + "."))
		mac.Write(evt)
		req, _ := http.NewRequest(http.MethodPost, e.hook, strings.NewReader(string(evt)))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Stripe-Signature", "t="+ts+",v1="+hex.EncodeToString(mac.Sum(nil)))
		resp, err := http.DefaultClient.Do(req)
		if err == nil {
			_ = resp.Body.Close()
			slog.Info("webhook", "session", s.ID, "status", resp.StatusCode)
			if resp.StatusCode < 500 {
				return
			}
		}
		time.Sleep(time.Duration(attempt+1) * time.Second)
	}
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

func env(k, d string) string {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		return v
	}
	return d
}

func main() {
	e := &emulator{sessions: map[string]*session{}, refunds: map[string]string{},
		public: strings.TrimRight(env("PUBLIC_URL", "http://localhost:8091"), "/"),
		hook:   env("WEBHOOK_URL", "http://common:8080/webhooks/payments"), secret: env("WEBHOOK_SECRET", "whsec_local")}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/checkout/sessions", e.create)
	mux.HandleFunc("GET /v1/checkout/sessions/{id}", e.read)
	mux.HandleFunc("POST /v1/refunds", e.refund)
	mux.HandleFunc("GET /v1/refunds", e.listRefunds)
	mux.HandleFunc("GET /v1/transfers", e.listTransfers)
	mux.HandleFunc("GET /pay/{id}", e.page)
	mux.HandleFunc("POST /pay/{id}", e.pay)
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte("ok")) })
	addr := ":" + env("PORT", "8091")
	slog.Info("stripe emulator", "addr", addr, "public", e.public)
	if err := http.ListenAndServe(addr, mux); err != nil {
		slog.Error("stripe emulator stopped", "error", err)
		os.Exit(1)
	}
}
