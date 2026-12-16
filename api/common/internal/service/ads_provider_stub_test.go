package service_test

import (
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
)

// providerStub is Paystack and Stripe as the ads flow sees them: it makes the
// hosted pages, answers Stripe's session read, and hands every other request to
// a verifier a test installs.
type providerStub struct {
	mu       sync.Mutex
	sessions map[string]*stripeStubSession
	verify   func(*http.Request) (*http.Response, error)
	refunds  []url.Values
	// refuseStripe and refusePaystack make session and page creation fail:
	// a 4xx is the provider saying no, paystackDown a 503 outage.
	refuseStripe, refusePaystack, paystackDown bool
	// refuseCurrency is Paystack's answer when its account lacks the currency: a 400 whose
	// error code is unsupported_currency (the message text may be anything).
	refuseCurrency bool
	// probe runs at the start of every provider call, as the object store's does: a test points it at the pool to
	// prove no connection is held while the provider is awaited.
	probe func(*http.Request)
}

type stripeStubSession struct {
	ID, Reference, Currency string
	Amount                  int64
	Paid                    bool
	Expired                 bool
}

func newProviderStub() *providerStub { return &providerStub{sessions: map[string]*stripeStubSession{}} }

func respond(r *http.Request, status int, body string) (*http.Response, error) {
	return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(body)), Header: http.Header{}, Request: r}, nil
}

func (p *providerStub) RoundTrip(r *http.Request) (*http.Response, error) {
	if p.probe != nil {
		p.probe(r)
	}
	path := r.URL.EscapedPath()
	switch {
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/transaction/initialize") && p.refuseCurrency:
		return respond(r, 400, `{"status":false,"message":"This merchant cannot take that one","type":"validation_error","code":"unsupported_currency"}`)
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/transaction/initialize") && p.refusePaystack:
		return respond(r, 400, `{"status":false,"message":"Currency not supported by merchant"}`)
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/transaction/initialize") && p.paystackDown:
		return respond(r, 503, `{}`)
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/v1/checkout/sessions") && p.refuseStripe:
		return respond(r, 400, `{"error":{"message":"Invalid currency"}}`)
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/expire"):
		id, _ := url.PathUnescape(strings.TrimSuffix(path, "/expire")[strings.LastIndex(strings.TrimSuffix(path, "/expire"), "/")+1:])
		p.mu.Lock()
		s := p.sessions[id]
		if s != nil && !s.Paid {
			s.Expired = true
		}
		p.mu.Unlock()
		if s == nil || s.Paid {
			return respond(r, 400, `{"error":{"message":"cannot expire"}}`)
		}
		return respond(r, 200, fmt.Sprintf(`{"id":%q,"status":"expired","payment_status":"unpaid","client_reference_id":%q}`, s.ID, s.Reference))
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/transaction/initialize"):
		var in struct {
			Reference string `json:"reference"`
		}
		body, _ := io.ReadAll(r.Body)
		_ = jsonUnmarshal(body, &in)
		return respond(r, 200, fmt.Sprintf(`{"status":true,"data":{"authorization_url":"https://checkout.paystack.test/%s"}}`, in.Reference))
	case r.Method == http.MethodPost && strings.HasSuffix(path, "/v1/checkout/sessions"):
		body, _ := io.ReadAll(r.Body)
		form, _ := url.ParseQuery(string(body))
		ref := form.Get("client_reference_id")
		var amount int64
		_, _ = fmt.Sscan(form.Get("line_items[0][price_data][unit_amount]"), &amount)
		s := &stripeStubSession{ID: "cs_test_" + ref, Reference: ref, Amount: amount, Currency: form.Get("line_items[0][price_data][currency]")}
		p.mu.Lock()
		p.sessions[s.ID] = s
		p.mu.Unlock()
		return respond(r, 200, fmt.Sprintf(`{"id":%q,"url":"https://checkout.stripe.test/%s","payment_status":"unpaid","client_reference_id":%q}`, s.ID, s.ID, ref))
	case r.Method == http.MethodGet && strings.Contains(path, "/v1/checkout/sessions/"):
		id, _ := url.PathUnescape(path[strings.LastIndex(path, "/")+1:])
		p.mu.Lock()
		s := p.sessions[id]
		p.mu.Unlock()
		if s == nil {
			return respond(r, 404, `{"error":{"message":"no such session"}}`)
		}
		status, state := "unpaid", "open"
		if s.Paid {
			status, state = "paid", "complete"
		}
		if s.Expired {
			state = "expired"
		}
		return respond(r, 200, fmt.Sprintf(`{"id":%q,"status":%q,"payment_status":%q,"amount_total":%d,"currency":%q,"client_reference_id":%q,"payment_intent":"pi_%s","livemode":false}`,
			s.ID, state, status, s.Amount, s.Currency, s.Reference, s.ID))
	}
	if p.verify != nil {
		return p.verify(r)
	}
	return respond(r, 404, `{"status":false}`)
}

// pay marks the Checkout Session of a reference as paid.
func (p *providerStub) pay(reference string) *stripeStubSession {
	p.mu.Lock()
	defer p.mu.Unlock()
	for _, s := range p.sessions {
		if s.Reference == reference {
			s.Paid = true
			return s
		}
	}
	return nil
}

// expire marks the Checkout Session of a reference as expired unpaid.
func (p *providerStub) expire(reference string) {
	p.mu.Lock()
	defer p.mu.Unlock()
	for _, s := range p.sessions {
		if s.Reference == reference {
			s.Expired = true
		}
	}
}

func (p *providerStub) sessionCount() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.sessions)
}
