package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/contract"
	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

const pusher = "apparule-push@p.iam.gserviceaccount.com"

type pushed struct {
	*settleWiring
	pub     *fakePublisher
	handled int
	handle  func(context.Context, json.RawMessage) error
	dead    int
	held    []map[string]string
}

// buildPubSub wires the server as BUS_DRIVER=pubsub: no lanes, push routes on the real router.
func buildPubSub(t *testing.T) (*pushed, http.Handler) {
	t.Helper()
	t.Setenv("K_SERVICE", "")
	t.Setenv("CLOUD_RUN_JOB", "")
	p := &pushed{pub: &fakePublisher{}}
	cfg := &config.Config{BusDriver: config.DriverPubSub, OnCloudRun: true, SchedulerAudience: audience, SchedulerInvokerEmail: scheduler}
	p.settleWiring = assembleSettle(settleParts{
		cfg: cfg, publisher: p.pub, setWake: func(func(context.Context, []string)) { t.Error("pubsub wires no wake") },
		verifier: tokenVerifier{}, app: &fakeApp{}, db: &fakeDB{},
	})
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	lanes := map[string]*kafka.Consumer{}
	for _, topic := range []string{kafka.TopicUploads, kafka.TopicResults, kafka.TopicRequests} {
		handle := func(ctx context.Context, data json.RawMessage) error {
			p.handled++
			if p.handle != nil {
				return p.handle(ctx, data)
			}
			return nil
		}
		r := kafka.NewRouter(topic, map[string]kafka.Handler{kafka.EventCaptureMeasured: handle, kafka.EventPaymentsOutcome: handle, kafka.EventAdsCampaignState: handle}, nil, c, nil)
		r.SetBackoff(time.Millisecond)
		r.SetDeadLetter(func(context.Context, kafka.DeadMessage) error { p.dead++; return nil })
		lanes[topic] = r
	}
	routes := pushRoutes(tokenVerifier{}, audience, []string{pusher}, lanes, bus.NewSlots(2), p.flushOutbox, func(_ context.Context, _ []byte, attrs map[string]string) (string, error) {
		p.held = append(p.held, attrs)
		return "h", nil
	}, nil)
	return p, p.handler(&handler.Handlers{}, nil, func(next http.Handler) http.Handler { return next }, nil, routes...)
}

func pushBody(t *testing.T, envelope string) string {
	t.Helper()
	raw, err := contract.Schemas.ReadFile("examples/" + envelope + ".json")
	if err != nil {
		t.Fatal(err)
	}
	return `{"message":{"data":"` + base64.StdEncoding.EncodeToString(raw) + `","messageId":"m1"},"subscription":"s","deliveryAttempt":1}`
}

func post(h http.Handler, ctx context.Context, path, bearer, body string) int {
	req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body)).WithContext(ctx)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Code
}

func TestPushRoutesAreGuardedByTheInvokerList(t *testing.T) {
	_, h := buildPubSub(t)
	body := pushBody(t, "capture.measured")
	for _, path := range []string{"/internal/pubsub/uploads", "/internal/pubsub/results", "/internal/pubsub/requests", "/internal/pubsub/payments"} {
		if code := post(h, context.Background(), path, "", body); code != http.StatusUnauthorized {
			t.Errorf("%s without a token = %d; want 401", path, code)
		}
		if code := post(h, context.Background(), path, uploads, body); code != http.StatusForbidden {
			t.Errorf("%s from another account = %d; want 403", path, code)
		}
		if code := post(h, context.Background(), path, pusher, body); code != http.StatusNoContent {
			t.Errorf("%s from the push account = %d; want 204", path, code)
		}
	}
}

func TestAPushedMessageIsHandledThenTheOutboxIsPublishedBeforeTheAnswer(t *testing.T) {
	p, h := buildPubSub(t)
	if code := post(h, context.Background(), "/internal/pubsub/results", pusher, pushBody(t, "capture.measured")); code != http.StatusNoContent {
		t.Fatalf("status %d", code)
	}
	if flushes, _ := p.pub.counts(); p.handled != 1 || flushes != 1 {
		t.Fatalf("handled %d, outbox flushes %d; want 1 and 1", p.handled, flushes)
	}
}

func TestAPushedMessageThatKeepsFailingIsKeptAndAcked(t *testing.T) {
	p, h := buildPubSub(t)
	p.handle = func(context.Context, json.RawMessage) error { return errors.New("database down") }
	if code := post(h, context.Background(), "/internal/pubsub/results", pusher, pushBody(t, "capture.measured")); code != http.StatusNoContent {
		t.Fatalf("status %d; want 204 as Kafka would commit", code)
	}
	if p.handled != 3 || p.dead != 1 {
		t.Fatalf("handled %d dead %d; want 3 attempts and one dead message", p.handled, p.dead)
	}
}

func TestAPushCancelledMidWorkAnswers5xx(t *testing.T) {
	p, h := buildPubSub(t)
	ctx, cancel := context.WithCancel(context.Background())
	p.handle = func(context.Context, json.RawMessage) error { cancel(); return errors.New("interrupted") }
	if code := post(h, ctx, "/internal/pubsub/results", pusher, pushBody(t, "capture.measured")); code != http.StatusServiceUnavailable {
		t.Fatalf("status %d; want 503 so Pub/Sub redelivers", code)
	}
}

func TestOnPubSubTheSettleOnlyPublishesTheOutboxAndAnswersCaughtUp(t *testing.T) {
	p, h := buildPubSub(t)
	p.pub.sent = 3 // rows keep arriving: a drain-and-publish settle would loop on this
	req := httptest.NewRequest(http.MethodPost, "/internal/settle", nil)
	req.Header.Set("Authorization", "Bearer "+scheduler)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"caught_up":true`) {
		t.Fatalf("settle = %d %s", rec.Code, rec.Body)
	}
	if flushes, _ := p.pub.counts(); flushes != 1 {
		t.Fatalf("flushes %d; want one publish", flushes)
	}
	p.pub.err = errors.New("pubsub away")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if !strings.Contains(rec.Body.String(), `"caught_up":false`) {
		t.Fatalf("a failed publish must not say caught up: %s", rec.Body)
	}
}

func TestOnPubSubReadinessNeedsOnlyTheDatabaseAndNoProducerIsWarmed(t *testing.T) {
	p, _ := buildPubSub(t)
	p.onRequest = true
	if err := p.ready(context.Background()); err != nil {
		t.Fatalf("ready = %v", err)
	}
	steps := warmSteps(&fakeWarmDB{}, struct{}{}, nil)
	if _, ok := steps["producer"]; ok || len(steps) != 1 {
		t.Fatalf("warm steps %v; want only the database", steps)
	}
}

type fakeWarmDB struct{}

func (*fakeWarmDB) Warm(context.Context, int) error { return nil }

// Phase 1: the payments route takes only commerce's money events (payment outcomes and campaign states); the shared
// results route still handles them (an older commerce may still publish there during the roll) and warns.
func TestCommerceMoneyEventsMoveToTheirOwnRoute(t *testing.T) {
	p, h := buildPubSub(t)
	var logs strings.Builder
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(prev) })
	money := []string{"payments.outcome", "ads.campaign_state"}
	for i, event := range money {
		if code := post(h, context.Background(), "/internal/pubsub/results", pusher, pushBody(t, event)); code != http.StatusNoContent || p.handled != i+1 {
			t.Fatalf("%s on the shared results route: status %d handled %d; want 204 and still handled", event, code, p.handled)
		}
	}
	if n := strings.Count(logs.String(), `"level":"WARN","msg":"commerce money event on the shared results route"`); n != 2 {
		t.Fatalf("want one warning each, got %q", logs.String())
	}
	if code := post(h, context.Background(), "/internal/pubsub/results", pusher, pushBody(t, "capture.measured")); code != http.StatusNoContent || p.handled != 3 {
		t.Fatalf("another results event: status %d handled %d; want 204 and handled", code, p.handled)
	}
	if code := post(h, context.Background(), "/internal/pubsub/payments", pusher, pushBody(t, "capture.measured")); code != http.StatusNoContent || p.handled != 3 {
		t.Fatalf("another event on the payments route: status %d handled %d; want 204 (held) and refused", code, p.handled)
	}
	if len(p.held) != 1 || p.held[0]["refused_route"] != "/internal/pubsub/payments" || p.held[0]["refused_reason"] != bus.ReasonRoute {
		t.Fatalf("held %v; want the refused event kept once with its route", p.held)
	}
	if !strings.Contains(logs.String(), `"msg":"event refused on the commerce money route"`) {
		t.Fatal("the refusal line the payments alert counts is gone")
	}
	for i, event := range money {
		if code := post(h, context.Background(), "/internal/pubsub/payments", pusher, pushBody(t, event)); code != http.StatusNoContent || p.handled != 4+i {
			t.Fatalf("%s on its own route: status %d handled %d; want 204 and handled", event, code, p.handled)
		}
	}
}
