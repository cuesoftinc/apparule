package proof

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const (
	appRecognized        = "PLAY_RECOGNIZED"
	meetsDeviceIntegrity = "MEETS_DEVICE_INTEGRITY"
	// DecodeTimeout bounds one decode, credentials included.
	DecodeTimeout = 5 * time.Second
	// MaxTokenAge is how far a token's request timestamp may be from now.
	MaxTokenAge = 5 * time.Minute
	// maxPlayToken bounds a token before it is sent to Google.
	maxPlayToken = 16 << 10
)

// ErrTokenRejected is Google refusing the token itself, as opposed to the
// verdict being unreadable.
var ErrTokenRejected = errors.New("proof: google rejected the token")

// Verdict is the part of a decoded Play Integrity token the check reads.
type Verdict struct {
	RequestPackageName string
	RequestHash        string
	TimestampMillis    int64
	AppRecognition     string
	DeviceRecognition  []string
	AppLicensing       string
	TestingResponse    bool
}

// Decoder turns an integrity token into its verdict. ErrTokenRejected means
// Google refused the token; any other error means the verdict could not be read.
type Decoder interface {
	Decode(ctx context.Context, token string) (*Verdict, error)
}

// PlayIntegrity judges an Android request by the Play Integrity verdict of its
// token: the app is Apparule's own package, recognised by Play, on a device
// that meets device integrity, and the token is bound to this request.
type PlayIntegrity struct {
	Decoder Decoder
	Package string
	Guard   ratelimit.ProofGuard
}

func (p *PlayIntegrity) Check(ctx context.Context, r Request, now time.Time) (string, error) {
	if r.Token == "" {
		if cleanClientError(r.ClientError) != "" {
			return ReasonTokenError, nil
		}
		return ReasonTokenMissing, nil
	}
	if len(r.Token) > maxPlayToken {
		return ReasonTokenTooLong, nil
	}
	verdict, err := p.decode(ctx, r.Token)
	if err != nil {
		if errors.Is(err, ErrTokenRejected) {
			noteError(ctx, err)
			return ReasonTokenRejected, nil
		}
		return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	noteVerdict(ctx, verdict, now)
	if reason := verdictProblem(verdict, p.Package, RequestHash(Purpose, r.Binding), now); reason != "" {
		return reason, nil
	}
	if p.Guard != nil {
		first, err := p.Guard.ClaimOnce(ctx, "play:"+hashOf(r.Token), spentTokenTTL)
		if err != nil {
			return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
		}
		if !first {
			return ReasonTokenReused, nil
		}
	}
	return "", nil
}

// verdictProblem is the first reason verdict fails for a request bound to
// wantHash at now, or empty when it passes. The licensing verdict is logged
// by Google's own response and never judged.
func verdictProblem(v *Verdict, pkg, wantHash string, now time.Time) string {
	switch {
	case v.RequestPackageName != pkg:
		return ReasonPackageMismatch
	case !equal(v.RequestHash, wantHash):
		return ReasonHashMismatch
	case !fresh(v.TimestampMillis, now):
		return ReasonTimestampStale
	case v.AppRecognition != appRecognized:
		return ReasonAppNotRecognized
	case !slices.Contains(v.DeviceRecognition, meetsDeviceIntegrity):
		return ReasonDeviceIntegrity
	}
	return ""
}

func fresh(timestampMillis int64, now time.Time) bool {
	if timestampMillis <= 0 {
		return false
	}
	age := now.Sub(time.UnixMilli(timestampMillis))
	return age <= MaxTokenAge && age >= -MaxTokenAge
}

// decode reads the token's verdict within the timeout, credentials included: a
// decoder that outlives it is left to finish on its own.
func (p *PlayIntegrity) decode(ctx context.Context, token string) (*Verdict, error) {
	if p.Decoder == nil {
		return nil, errors.New("no decoder configured")
	}
	ctx, cancel := context.WithTimeout(ctx, DecodeTimeout)
	defer cancel()
	type result struct {
		verdict *Verdict
		err     error
	}
	done := make(chan result, 1)
	go func() {
		verdict, err := p.Decoder.Decode(ctx, token)
		done <- result{verdict, err}
	}()
	select {
	case r := <-done:
		if r.err == nil && r.verdict == nil {
			return nil, errors.New("decode returned no verdict")
		}
		return r.verdict, r.err
	case <-ctx.Done():
		return nil, fmt.Errorf("decode: %w", ctx.Err())
	}
}
