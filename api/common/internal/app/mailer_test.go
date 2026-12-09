package app

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
)

func TestMailerLogsCodesOnlyWhenALocalRunAsks(t *testing.T) {
	for _, tt := range []struct {
		name     string
		cfg      config.Config
		wantLog  bool
		wantNone bool
	}{
		{"local without a key or opt-in sends nothing", config.Config{}, false, true},
		{"local opt-in logs", config.Config{Mail: config.Mail{LogOnly: true}}, true, false},
		{"Cloud Run opt-in is ignored", config.Config{OnCloudRun: true, Mail: config.Mail{LogOnly: true}}, false, true},
		{"compose or k8s without a key sends nothing", config.Config{OnCloudRun: false}, false, true},
		{"a Brevo key wins", config.Config{Mail: config.Mail{BrevoAPIKey: "k", BrevoFromEmail: "f@example.com", LogOnly: true}}, false, false},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got := mailer(&tt.cfg)
			_, isLog := got.(mail.Log)
			if isLog != tt.wantLog || (got == nil) != tt.wantNone {
				t.Fatalf("mailer = %T", got)
			}
		})
	}
}

func TestSMSSenderIsBrevoOnlyWithItsKey(t *testing.T) {
	if got := smsSender(&config.Config{}); got != nil {
		t.Fatalf("no key must wire no sender, got %T", got)
	}
	got := smsSender(&config.Config{Mail: config.Mail{BrevoAPIKey: "k", BrevoSMSSender: "Apparule"}})
	if _, ok := got.(*sms.Brevo); !ok {
		t.Fatalf("a key must wire Brevo, got %T", got)
	}
}
