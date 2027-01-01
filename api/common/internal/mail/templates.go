package mail

import (
	"fmt"
	"log/slog"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
)

// Designed draws slots through the Apparule email layout into a message: the HTML part and its plain-text twin.
// Slots the layout refuses fall back to the text alone, which Send then draws in the same layout.
func Designed(to, subject string, s email.Slots) Message {
	html, text, err := email.Render(s)
	if err != nil {
		slog.Error("email slots refused by the layout", "step", "mail", "error", err)
		lines := append([]string{s.Headline}, s.Paragraphs...)
		if s.Button != nil {
			lines = append(lines, s.Button.Label+": "+s.Button.Href)
		}
		return Message{To: to, Subject: subject, Text: strings.Join(lines, "\n\n")}
	}
	return Message{To: to, Subject: subject, Text: text, HTML: html}
}

// minutesText is a count of minutes in lang: "1 minute", "10 minutes".
func minutesText(lang string, n int) string { return i18n.TN(lang, "mail.minutes", n) }

// chrome is what the layout draws around any email's words: its language, direction and footer labels.
func chrome(lang string, s email.Slots) email.Slots {
	lang = i18n.Of(lang)
	if lang == i18n.Default {
		return s
	}
	s.Lang, s.Dir = lang, i18n.Dir(lang)
	s.Footer = &email.Footer{
		Privacy:   i18n.T(lang, "mail.footer.privacy"),
		Terms:     i18n.T(lang, "mail.footer.terms"),
		Questions: i18n.T(lang, "mail.footer.questions"),
	}
	return s
}

// SignInCodeSlots is the sign-in code email. The code is only in the box and the text twin: never in the subject or the preheader.
func SignInCodeSlots(code string, minutes int) email.Slots {
	return SignInCodeSlotsIn(i18n.Default, code, minutes)
}

// SignInCodeSlotsIn is SignInCodeSlots in lang.
func SignInCodeSlotsIn(lang, code string, minutes int) email.Slots {
	mins := minutesText(lang, minutes)
	return chrome(lang, email.Slots{
		Title:      i18n.T(lang, "mail.sign_in.title"),
		Preheader:  i18n.T(lang, "mail.sign_in.preheader", "minutes", mins),
		Eyebrow:    i18n.T(lang, "mail.sign_in.eyebrow"),
		Headline:   i18n.T(lang, "mail.sign_in.title"),
		Paragraphs: []string{i18n.T(lang, "mail.sign_in.body")},
		Code:       &email.Code{Value: code, Caption: i18n.T(lang, "mail.sign_in.caption", "minutes", mins)},
		Notes:      []string{i18n.T(lang, "mail.sign_in.note")},
		Reason:     i18n.T(lang, "mail.sign_in.reason"),
	})
}

// SignInCode is the message that carries a sign-in code, written in lang (English when it is none of the five).
func SignInCode(to, lang, code string, minutes int) Message {
	return Designed(to, i18n.T(lang, "mail.sign_in.subject"), SignInCodeSlotsIn(lang, code, minutes))
}

// DeletionCancelledSlots is the notice that signing in cancelled a pending account deletion.
func DeletionCancelledSlots(notice string) email.Slots {
	return DeletionCancelledSlotsIn(i18n.Default, notice)
}

// DeletionCancelledSlotsIn is DeletionCancelledSlots in lang.
func DeletionCancelledSlotsIn(lang, notice string) email.Slots {
	return chrome(lang, email.Slots{
		Title:      i18n.T(lang, "mail.deleted.title"),
		Preheader:  i18n.T(lang, "mail.deleted.preheader"),
		Eyebrow:    i18n.T(lang, "mail.deleted.eyebrow"),
		Headline:   i18n.T(lang, "mail.deleted.title"),
		Paragraphs: []string{notice, i18n.T(lang, "mail.deleted.secure")},
		Reason:     i18n.T(lang, "mail.deleted.reason"),
	})
}

// DeletionCancelled is the message that tells an account its deletion was cancelled, written in lang.
func DeletionCancelled(to, lang, notice string) Message {
	return Designed(to, i18n.T(lang, "mail.deleted.subject"), DeletionCancelledSlotsIn(lang, notice))
}

// ClientCopyMeasure is one line of a client's copy: a measure's name and its value in centimetres.
type ClientCopyMeasure struct {
	Name    string
	ValueCM float64
	ToFloor bool
	// LessCertain puts LessCertainMark behind the value and its line under the list.
	LessCertain bool
}

// LessCertainMark stands behind a value a photo reads less well, wherever a list is printed.
const LessCertainMark = " *"

// LessCertainNote is the line under a list that explains LessCertainMark.
func LessCertainNote(lang string) string { return "* " + i18n.T(lang, "measure.less_certain") }

// ClientCopySlots is the email that sends a client their measurements: the values, the link that shows them without
// an account, and the line that says how to stop copies like it.
func ClientCopySlots(lang, designer, link string, measures []ClientCopyMeasure) email.Slots {
	rows := make([]email.Row, len(measures))
	notes := []string{i18n.T(lang, "mail.client_copy.note")}
	for i, m := range measures {
		rows[i] = email.Row{Label: MeasureLabel(m.Name, m.ToFloor), Value: fmt.Sprintf("%.1f cm / %.1f in", m.ValueCM, m.ValueCM/2.54)}
		if m.LessCertain {
			rows[i].Value += LessCertainMark
			if len(notes) == 1 {
				notes = append([]string{LessCertainNote(lang)}, notes...)
			}
		}
	}
	return chrome(lang, email.Slots{
		Title:      i18n.T(lang, "mail.client_copy.headline", "designer", designer),
		Preheader:  i18n.T(lang, "mail.client_copy.preheader", "designer", designer),
		Eyebrow:    i18n.T(lang, "mail.client_copy.eyebrow"),
		Headline:   i18n.T(lang, "mail.client_copy.headline", "designer", designer),
		Paragraphs: []string{i18n.T(lang, "mail.client_copy.body", "designer", designer)},
		Rows:       rows,
		Button:     &email.Button{Label: i18n.T(lang, "mail.client_copy.button"), Href: link},
		Notes:      notes,
		Reason:     i18n.T(lang, "mail.client_copy.reason", "designer", designer),
	})
}

// ClientCopy is the message that sends a client their measurements, written in lang.
func ClientCopy(to, lang, designer, link string, measures []ClientCopyMeasure) Message {
	return Designed(to, i18n.T(lang, "mail.client_copy.subject", "designer", designer), ClientCopySlots(lang, designer, link, measures))
}

// ClientConsentSlots is the email that asks a shop customer for consent: who is asking, the measures the link's page
// lists, the button that opens it and the line that says how long it works and that a parent answers for under 18.
func ClientConsentSlots(lang, designer, link string, measures []string) email.Slots {
	labels := make([]string, len(measures))
	for i, m := range measures {
		labels[i] = MeasureLabel(m, false)
	}
	return chrome(lang, email.Slots{
		Title:     i18n.T(lang, "mail.client_consent.headline", "designer", designer),
		Preheader: i18n.T(lang, "mail.client_consent.preheader", "designer", designer),
		Eyebrow:   i18n.T(lang, "mail.client_consent.eyebrow"),
		Headline:  i18n.T(lang, "mail.client_consent.headline", "designer", designer),
		Paragraphs: []string{i18n.T(lang, "mail.client_consent.body", "designer", designer),
			i18n.T(lang, "mail.client_consent.measures", "list", strings.Join(labels, ", "))},
		Button: &email.Button{Label: i18n.T(lang, "mail.client_consent.button"), Href: link},
		Notes:  []string{i18n.T(lang, "mail.client_consent.note")},
		Reason: i18n.T(lang, "mail.client_consent.reason", "designer", designer),
	})
}

// ClientConsent is the message that asks a shop customer for consent, written in lang.
func ClientConsent(to, lang, designer, link string, measures []string) Message {
	return Designed(to, i18n.T(lang, "mail.client_consent.subject", "designer", designer), ClientConsentSlots(lang, designer, link, measures))
}

// MeasureLabel writes a measure's name as a row label: "shoulder_width" is "Shoulder width". A length taken to the floor says so, or a
// tailor cuts it as the finished length.
func MeasureLabel(name string, toFloor bool) string {
	label := strings.ReplaceAll(strings.TrimSpace(name), "_", " ")
	if label == "" {
		return label
	}
	if toFloor {
		label += ", to the floor"
	}
	return strings.ToUpper(label[:1]) + label[1:]
}
