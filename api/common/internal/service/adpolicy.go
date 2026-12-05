package service

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

// AdPolicyRequest is what the text policy reads: the headline, the promoted
// post's caption and any text on the creative (flows/ads.md §4).
type AdPolicyRequest struct {
	CampaignID string `json:"campaign_id"`
	CreativeID string `json:"creative_id"`
	Kind       string `json:"kind"`
	Headline   string `json:"headline,omitempty"`
	Caption    string `json:"caption,omitempty"`
}

// AdPolicyResult is POST /v1/ad-policy's answer (api.md §2.11).
type AdPolicyResult struct {
	Decision   string `json:"decision"` // allowed | refused | unsure
	Reason     string `json:"reason,omitempty"`
	DecisionID string `json:"decision_id,omitempty"`
}

// AdPolicy checks an ad's text. An error means unreachable: the ad is never approved.
type AdPolicy interface {
	Check(ctx context.Context, in AdPolicyRequest) (AdPolicyResult, error)
}

// AdPolicyHTTP calls api/moderation.
type AdPolicyHTTP struct {
	BaseURL string
	Client  *http.Client
}

func NewAdPolicyHTTP(base string) *AdPolicyHTTP {
	return &AdPolicyHTTP{BaseURL: strings.TrimRight(base, "/"), Client: &http.Client{Timeout: 10 * time.Second}}
}

func (a *AdPolicyHTTP) Check(ctx context.Context, in AdPolicyRequest) (AdPolicyResult, error) {
	var out AdPolicyResult
	body, _ := json.Marshal(in)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, a.BaseURL+"/v1/ad-policy", bytes.NewReader(body))
	if err != nil {
		return out, err
	}
	req.Header.Set("Content-Type", "application/json")
	if os.Getenv("K_SERVICE") != "" || os.Getenv("CLOUD_RUN_JOB") != "" {
		token, err := a.idToken(ctx)
		if err != nil {
			return out, err
		}
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := a.Client.Do(req)
	if err != nil {
		return out, err
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<16))
	if resp.StatusCode != http.StatusOK {
		return out, fmt.Errorf("ad policy answered HTTP %d", resp.StatusCode)
	}
	if err := json.Unmarshal(raw, &out); err != nil {
		return out, err
	}
	switch out.Decision {
	case "allowed", "unsure":
	case "refused":
		if _, ok := adReasons[out.Reason]; !ok {
			return out, errors.New("ad policy refused without a known reason")
		}
	default:
		return out, errors.New("ad policy answered an unknown decision")
	}
	return out, nil
}

func (a *AdPolicyHTTP) idToken(ctx context.Context) (string, error) {
	u := "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity?audience=" + url.QueryEscape(a.BaseURL)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Metadata-Flavor", "Google")
	resp, err := a.Client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<14))
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("identity token answered HTTP %d", resp.StatusCode)
	}
	return strings.TrimSpace(string(raw)), nil
}
