// Package mail sends the transactional email api/common itself needs: the
// sign-in code. Brevo's REST API carries it, as it does the money emails.
package mail

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"
)

// Message is one email: plain text, and HTML when the text alone cannot carry
// a link.
type Message struct {
	To      string
	Subject string
	Text    string
	// HTML replaces the escaped text as the HTML part when set; its caller
	// escapes every value it puts in.
	HTML string
}

// Sender delivers a message or reports why not.
type Sender interface {
	Send(ctx context.Context, m Message) error
}

const brevoURL = "https://api.brevo.com/v3/smtp/email"

// Brevo is the Brevo REST sender.
type Brevo struct {
	apiKey string
	from   struct{ Email, Name string }
	url    string
	client *http.Client
}

// NewBrevo builds the sender. url overrides Brevo's endpoint for tests.
func NewBrevo(apiKey, fromEmail, fromName, url string) *Brevo {
	if url == "" {
		url = brevoURL
	}
	b := &Brevo{apiKey: apiKey, url: url, client: &http.Client{Timeout: 10 * time.Second}}
	b.from.Email, b.from.Name = fromEmail, fromName
	return b
}

// Reserved returns whether an address is on a domain no mailbox can exist on
// (the reserved top-level domains of RFC 2606 and 6761): the seed's accounts live there, so nothing is sent to them.
func Reserved(address string) bool {
	at := strings.LastIndexByte(address, '@')
	domain := strings.ToLower(strings.TrimSpace(address[at+1:]))
	for _, tld := range []string{".test", ".invalid", ".example", ".localhost"} {
		if domain == tld[1:] || strings.HasSuffix(domain, tld) {
			return true
		}
	}
	return false
}

// Send drops a message to a reserved address without calling Brevo and reports
// success, so a request for such an address behaves as for any other.
func (b *Brevo) Send(ctx context.Context, m Message) error {
	if Reserved(m.To) {
		slog.InfoContext(ctx, "mail not sent: reserved address", "step", "mail")
		return nil
	}
	htmlContent := m.HTML
	if htmlContent == "" {
		htmlContent = "<p>" + html.EscapeString(m.Text) + "</p>"
	}
	body, err := json.Marshal(map[string]any{
		"sender":      map[string]string{"email": b.from.Email, "name": b.from.Name},
		"to":          []map[string]string{{"email": m.To}},
		"subject":     m.Subject,
		"textContent": m.Text,
		"htmlContent": htmlContent,
	})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, b.url, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("api-key", b.apiKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	resp, err := b.client.Do(req)
	if err != nil {
		return fmt.Errorf("brevo: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 1<<16))
	if resp.StatusCode >= 300 {
		return fmt.Errorf("brevo: refused with status %d", resp.StatusCode)
	}
	return nil
}

// Log is the local stub: it logs the message instead of sending it. The server
// uses it only off Cloud Run, never in a deployment.
type Log struct{}

func (Log) Send(ctx context.Context, m Message) error {
	slog.InfoContext(ctx, "mail stub: not sent", "to", m.To, "subject", m.Subject, "text", m.Text)
	return nil
}
