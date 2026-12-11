package service

import (
	"encoding/json"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
)

func consentFixture(t *testing.T, id string) email.Slots {
	t.Helper()
	raw, err := os.ReadFile("../../contract/email/fixtures.json")
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Fixtures []struct {
			ID    string      `json:"id"`
			Slots email.Slots `json:"slots"`
		} `json:"fixtures"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for _, f := range doc.Fixtures {
		if f.ID == id {
			return f.Slots
		}
	}
	t.Fatalf("no fixture %q", id)
	return email.Slots{}
}

func TestParentConsentEmailIsTheFixtures(t *testing.T) {
	expires := time.Date(2026, 12, 17, 9, 0, 0, 0, time.UTC)
	declined := time.Date(2026, 12, 4, 15, 0, 0, 0, time.UTC)
	m := &consentMail{to: "p@example.com", expires: expires, link: "https://apparule.com/parent-consent#q7Rk2vNn5xW0aEoPz3JdYtL8mBcGfH1uSi4VeXw"}
	if got, want := parentConsentSlots(m), consentFixture(t, "common-parent-consent"); !reflect.DeepEqual(got, want) {
		t.Errorf("first ask: %+v, fixture %+v", got, want)
	}
	m.declinedOn = &declined
	if got, want := parentConsentSlots(m), consentFixture(t, "common-parent-consent-asked-again"); !reflect.DeepEqual(got, want) {
		t.Errorf("asked again: %+v, fixture %+v", got, want)
	}
}

func TestParentConsentReminderAndAskedAgainSayWhySubjectAndEyebrow(t *testing.T) {
	declined := time.Date(2026, 12, 4, 15, 0, 0, 0, time.UTC)
	m := &consentMail{to: "p@example.com", expires: time.Now().Add(time.Hour), link: "https://apparule.com/parent-consent#abc", reminder: true, declinedOn: &declined}
	msg := parentConsentMessage(m)
	if msg.Subject != "Reminder: Asked again: Approve an Apparule account for someone in your care" || msg.To != "p@example.com" {
		t.Errorf("subject = %q", msg.Subject)
	}
	if s := parentConsentSlots(m); s.Eyebrow != "Parent Approval Reminder" || s.Button.Href != m.link {
		t.Errorf("slots = %+v", s)
	}
	if !strings.Contains(msg.HTML, `href="https://apparule.com/parent-consent#abc"`) || !strings.Contains(msg.Text, "Approve or Decline: https://apparule.com/parent-consent#abc") {
		t.Errorf("the link is not in both parts: %q", msg.Text)
	}
}
