package proof

import (
	"log/slog"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// FromConfig builds the verifier the settings describe. A platform in off
// mode gets no checker; Google credentials are looked up on the first Android
// decode, so a machine with none still starts.
func FromConfig(c config.HumanProof, db *repository.DB, challenges Challenges, guard ratelimit.ProofGuard) *Verifier {
	o := Options{
		WebMode: c.TurnstileMode, AndroidMode: c.PlayIntegrityMode, IOSMode: c.AppAttestMode,
		Guard: guard, Challenges: challenges, SourceHourly: c.SourceHourly, Log: slog.Default(),
	}
	if c.TurnstileMode != config.ProofOff {
		o.Web = &Turnstile{Secret: c.TurnstileSecret, Hostnames: c.TurnstileHostnames, URL: c.TurnstileVerifyURL, Guard: guard}
	}
	if c.PlayIntegrityMode != config.ProofOff {
		o.Android = &PlayIntegrity{Decoder: NewGoogle(c.PlayIntegrityServiceAccount, c.PlayIntegrityPackage), Package: c.PlayIntegrityPackage, Guard: guard}
	}
	if c.AppAttestMode != config.ProofOff {
		o.IOS = &AppAttest{AppID: c.AppAttestAppID, Environment: c.AppAttestEnvironment, Keys: PostgresKeys{DB: db}, Challenges: challenges}
	}
	return New(o)
}
