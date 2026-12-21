package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/contract"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

type tokenVerifier struct{}

func (tokenVerifier) Verify(_ context.Context, token, aud string) (handler.Claims, error) {
	if aud != "https://live" {
		return handler.Claims{}, errors.New("wrong audience")
	}
	return handler.Claims{Email: token, EmailVerified: true}, nil
}

func TestThePushRouteHandlesLiveRequestedBehindTheInvokerGuard(t *testing.T) {
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	var handled int
	router := kafka.NewRouter(kafka.TopicRequests, map[string]kafka.Handler{kafka.EventLiveRequested: func(_ context.Context, _ json.RawMessage) error {
		handled++
		return nil
	}}, nil, c, nil)
	router.SetBackoff(time.Millisecond)
	h := pushHandler(tokenVerifier{}, "https://live", []string{"push@p"}, router)

	raw, err := contract.Schemas.ReadFile("examples/live.requested.json")
	if err != nil {
		t.Fatal(err)
	}
	body := `{"message":{"data":"` + base64.StdEncoding.EncodeToString(raw) + `","messageId":"m"},"subscription":"s"}`
	for bearer, want := range map[string]int{"": http.StatusUnauthorized, "other@p": http.StatusForbidden, "push@p": http.StatusNoContent} {
		req := httptest.NewRequest(http.MethodPost, "/internal/pubsub", strings.NewReader(body))
		if bearer != "" {
			req.Header.Set("Authorization", "Bearer "+bearer)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Errorf("caller %q = %d; want %d", bearer, rec.Code, want)
		}
	}
	if handled != 1 {
		t.Fatalf("handled %d; want only the push account's call", handled)
	}
}
