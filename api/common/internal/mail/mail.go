// Package mail sends the transactional email api/common itself needs: the
// sign-in code, the deletion notice and the parent's approval link. Brevo's
// REST API carries it, as it does the money emails. Every message is drawn in
// the Apparule email layout (contract/email), the one api/commerce draws too.
package mail

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
)

// Message is one email: its plain-text twin and the HTML part. Designed draws
// both from the layout; a message with no HTML is drawn in the layout by Send.
type Message struct {
	To      string
	Subject string
	Text    string
	// HTML is the part drawn by the layout, whose engine escapes every value.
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
		var err error
		if htmlContent, err = plainInLayout(m); err != nil {
			return err
		}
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

// plainInLayout draws a message that came with text only: the subject is the
// headline and each blank-line paragraph of the text is a paragraph.
func plainInLayout(m Message) (string, error) {
	title := strings.TrimSpace(m.Subject)
	if title == "" {
		title = "Apparule"
	}
	var paragraphs []string
	for _, p := range strings.Split(m.Text, "\n\n") {
		if p = strings.TrimSpace(p); p != "" {
			paragraphs = append(paragraphs, p)
		}
	}
	out, _, err := email.Render(email.Slots{Title: title, Headline: title, Paragraphs: paragraphs})
	return out, err
}

// Log is the local stub: it logs the message instead of sending it. The server
// uses it only off Cloud Run, never in a deployment.
type Log struct{}

func (Log) Send(ctx context.Context, m Message) error {
	slog.InfoContext(ctx, "mail stub: not sent", "to", m.To, "subject", m.Subject, "text", m.Text)
	return nil
}
