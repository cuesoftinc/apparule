package proof

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"sync"

	"google.golang.org/api/googleapi"
	"google.golang.org/api/impersonate"
	"google.golang.org/api/option"
	pi "google.golang.org/api/playintegrity/v1"
)

// Google decodes tokens through the Play Integrity API as the verifier service
// account of the Play-linked project, impersonated from the server's own
// Google identity; no key file is read.
type Google struct {
	pkg     string
	account string
	build   func(ctx context.Context) (*pi.Service, error)

	mu  sync.Mutex
	svc *pi.Service
}

// NewGoogle decodes tokens of package pkg as serviceAccount. Credentials are
// looked up on the first decode, so a machine with none still starts.
func NewGoogle(serviceAccount, pkg string) *Google {
	return &Google{pkg: pkg, account: serviceAccount, build: func(ctx context.Context) (*pi.Service, error) {
		source, err := impersonate.CredentialsTokenSource(ctx, impersonation(serviceAccount))
		if err != nil {
			return nil, err
		}
		return pi.NewService(ctx, option.WithTokenSource(source))
	}}
}

// impersonation is the identity the decoder takes: the verifier service
// account, with the one scope the decode call needs.
func impersonation(serviceAccount string) impersonate.CredentialsConfig {
	return impersonate.CredentialsConfig{TargetPrincipal: serviceAccount, Scopes: []string{pi.PlayintegrityScope}}
}

// WithEndpoint points the decoder at another API host through client, for tests.
func (g *Google) WithEndpoint(base string, client *http.Client) *Google {
	g.build = func(ctx context.Context) (*pi.Service, error) {
		return pi.NewService(ctx, option.WithEndpoint(base), option.WithHTTPClient(client))
	}
	return g
}

func (g *Google) service(ctx context.Context) (*pi.Service, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.svc == nil {
		svc, err := g.build(context.WithoutCancel(ctx))
		if err != nil {
			return nil, fmt.Errorf("google credentials: %w", err)
		}
		g.svc = svc
	}
	return g.svc, nil
}

// Decode asks Google for the token's verdict. A 400 is Google refusing the
// token (ErrTokenRejected); every other failure means the verdict could not
// be read.
func (g *Google) Decode(ctx context.Context, token string) (*Verdict, error) {
	svc, err := g.service(ctx)
	if err != nil {
		return nil, err
	}
	resp, err := svc.V1.DecodeIntegrityToken(g.pkg, &pi.DecodeIntegrityTokenRequest{IntegrityToken: token}).Context(ctx).Do()
	if err != nil {
		var apiErr *googleapi.Error
		if errors.As(err, &apiErr) && apiErr.Code == http.StatusBadRequest {
			return nil, fmt.Errorf("%w: %s", ErrTokenRejected, apiErr.Message)
		}
		return nil, fmt.Errorf("decode: %w", err)
	}
	return verdictOf(resp.TokenPayloadExternal), nil
}

func verdictOf(p *pi.TokenPayloadExternal) *Verdict {
	v := &Verdict{}
	if p == nil {
		return v
	}
	if d := p.RequestDetails; d != nil {
		v.RequestPackageName, v.RequestHash, v.TimestampMillis = d.RequestPackageName, d.RequestHash, d.TimestampMillis
	}
	if a := p.AppIntegrity; a != nil {
		v.AppRecognition = a.AppRecognitionVerdict
	}
	if d := p.DeviceIntegrity; d != nil {
		v.DeviceRecognition = d.DeviceRecognitionVerdict
	}
	if a := p.AccountDetails; a != nil {
		v.AppLicensing = a.AppLicensingVerdict
	}
	if t := p.TestingDetails; t != nil {
		v.TestingResponse = t.IsTestingResponse
	}
	return v
}
