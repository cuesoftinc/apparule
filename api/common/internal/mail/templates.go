package mail

import (
	"fmt"
	"log/slog"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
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

func minutesText(n int) string {
	if n == 1 {
		return "1 minute"
	}
	return fmt.Sprintf("%d minutes", n)
}

// SignInCodeSlots is the sign-in code email. The code is only in the box and the text twin: never in the subject or the preheader.
func SignInCodeSlots(code string, minutes int) email.Slots {
	return email.Slots{
		Title:      "Your sign-in code",
		Preheader:  "Use the code inside to sign in. It expires in " + minutesText(minutes) + ".",
		Eyebrow:    "Sign-In Code",
		Headline:   "Your sign-in code",
		Paragraphs: []string{"Use this code to sign in to Apparule. It works once."},
		Code:       &email.Code{Value: code, Caption: "Expires in " + minutesText(minutes)},
		Notes:      []string{"If you did not ask for this code, you can ignore this email."},
		Reason:     "You get this email because someone asked to sign in to Apparule with this address.",
	}
}

// SignInCode is the message that carries a sign-in code.
func SignInCode(to, code string, minutes int) Message {
	return Designed(to, "Your Apparule sign-in code", SignInCodeSlots(code, minutes))
}

// DeletionCancelledSlots is the notice that signing in cancelled a pending account deletion.
func DeletionCancelledSlots(notice string) email.Slots {
	return email.Slots{
		Title:      "Your account deletion was cancelled",
		Preheader:  "You signed in, so your Apparule account stays open.",
		Eyebrow:    "Account Update",
		Headline:   "Your account deletion was cancelled",
		Paragraphs: []string{notice, "If this was not you, secure the account you sign in with."},
		Reason:     "You get this email because you signed in to an account that was waiting to be deleted.",
	}
}

// DeletionCancelled is the message that tells an account its deletion was cancelled.
func DeletionCancelled(to, notice string) Message {
	return Designed(to, "Your Apparule account deletion was cancelled", DeletionCancelledSlots(notice))
}
