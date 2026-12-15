package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

const (
	// bodyModelVersion is in every body key: a new one rebuilds each stored body on its next read (3: heavy builds keep their girths, no head speckles).
	bodyModelVersion = 3
	bodyModelTTL     = time.Hour
	bodyScan         = 20
	// bodyBuildStale is how long a build may run before it is asked for again; bodyBuildRetry how long a failed one is shown before it is.
	bodyBuildStale = 10 * time.Minute
	bodyBuildRetry = 30 * time.Second
	// bodyFitsDay caps the builds one account starts a day; bodyCallsMin the reads of the body a minute.
	bodyFitsDay  = 40
	bodyCallsMin = 30
)

// BodyPrefix is where one customer's body meshes live, so erasing a customer removes them.
func BodyPrefix(store storage.Store, customerID string) string {
	return store.Prefix() + "/bodies/" + customerID + "/"
}

func bodyObject(store storage.Store, customerID, key string) string {
	return BodyPrefix(store, customerID) + key + ".glb"
}

// bodyExists reads the store's listing of the exact key, never the object.
func (s *Services) bodyExists(ctx context.Context, object string) (bool, error) {
	list, err := s.Store.List(ctx, object)
	if err != nil {
		return false, err
	}
	for _, o := range list {
		if o.Key == object {
			return true, nil
		}
	}
	return false, nil
}

// bodyGirths are the measurements the fitted body is shaped by (the chest stands for the bust).
var bodyGirths = map[string]string{"bust": "bust", "chest": "bust", "waist": "waist", "hip": "hip"}

// BodyModel is the caller's 3D body (GET /me/body): the glb fitted to their
// newest saved measurements, built once per measurement set and kept in the
// store. It never waits for a build: a body with no glb yet starts one (or
// finds it running) and answers building at once; the build runs in
// api/segmentation and its result lands through apparule.body.mesh_result.
// status is "no_measurements" until a saved session carries a height and a
// waist with one other girth, "failed" (with a reason) when the build failed.
func (s *Services) BodyModel(ctx context.Context, p *Principal) (*model.BodyModel, error) {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "body_mesh", Max: bodyCallsMin, Window: time.Minute}); err != nil {
		return nil, err
	}
	var (
		sess     *repository.SessionRow
		girths   map[string]float64
		template *string
		row      repository.BodyLookRow
		build    *repository.BodyBuildRow
	)
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if template, row, err = repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID); err != nil {
			return err
		}
		if build, err = repository.GetBodyBuild(ctx, tx, p.SelfCustomerID); err != nil {
			return err
		}
		sess, girths, err = bodySession(ctx, tx, p.SelfCustomerID, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	if sess != nil {
		sex := bodySexOf(row.Choice, template, sess.Template)
		look := bodyLookOf(sex, row)
		height := math.Round(*sess.InputHeightCM*10) / 10
		key := bodyKey(height, girths) + "-" + lookKey(sex, look)
		at := sess.CreatedAt
		out := &model.BodyModel{Status: "ready", Key: key, SessionID: sess.ID, MeasuredAt: &at, Sex: sex, Look: look}
		object := bodyObject(s.Store, p.SelfCustomerID, key)
		have, err := s.bodyExists(ctx, object)
		if err != nil {
			return nil, err
		}
		if have {
			if out.ModelURL, err = s.Store.SignedURL(ctx, object, bodyModelTTL); err != nil {
				return nil, err
			}
			return out, nil
		}
		out.Status, out.Reason, err = s.bodyBuild(ctx, p, build, key, height, girths, sex, look)
		return out, err
	}
	sex := bodySexOf(row.Choice, template, nil)
	return &model.BodyModel{Status: "no_measurements", Sex: sex, Look: bodyLookOf(sex, row)}, nil
}

// bodySession is the caller's newest session (of the last bodyScan) whose measures
// make a body: a height and the waist with one more girth, or bust, waist and hip
// when full. A newer partial session never hides an older whole one, so Measure's
// body and Try On's fit read the same session; nil when there is none.
func bodySession(ctx context.Context, tx pgx.Tx, customerID string, full bool) (*repository.SessionRow, map[string]float64, error) {
	sessions, err := repository.ListSessions(ctx, tx, customerID, 0, bodyScan)
	if err != nil {
		return nil, nil, err
	}
	for _, sess := range sessions {
		if girths, ok := bodyGirthsOf(sess); ok && (!full || len(girths) == 3) {
			return sess, girths, nil
		}
	}
	return nil, nil, nil
}

func bodyGirthsOf(row *repository.SessionRow) (map[string]float64, bool) {
	if row.InputHeightCM == nil || *row.InputHeightCM < 100 || *row.InputHeightCM > 230 {
		return nil, false
	}
	out := map[string]float64{}
	for _, m := range row.Measurements {
		if k, ok := bodyGirths[m.Name]; ok && m.ValueCM >= 20 && m.ValueCM <= 250 {
			out[k] = math.Round(m.ValueCM*10) / 10
		}
	}
	_, waist := out["waist"]
	return out, waist && len(out) >= 2
}

func bodyKey(height float64, girths map[string]float64) string {
	names := make([]string, 0, len(girths))
	for k := range girths {
		names = append(names, k)
	}
	sort.Strings(names)
	var b strings.Builder
	fmt.Fprintf(&b, "v%d|h%.1f", bodyModelVersion, height)
	for _, k := range names {
		fmt.Fprintf(&b, "|%s%.1f", k, girths[k])
	}
	sum := sha256.Sum256([]byte(b.String()))
	return hex.EncodeToString(sum[:16])
}

// lookKey names the sex and look a body is built with; a body's key is its measurement set's key, a dash and this.
func lookKey(sex string, look model.BodyLook) string {
	sum := sha256.Sum256([]byte(strings.Join([]string{sex, look.Hair, look.HairColour, look.SkinTone}, "|")))
	return hex.EncodeToString(sum[:6])
}

// dropOtherLooks deletes the meshes of the same measurement set built with another sex or look; the one just stored stays.
func (s *Services) dropOtherLooksOf(ctx context.Context, customerID, key string) {
	set, _, _ := strings.Cut(key, "-")
	list, err := s.Store.List(ctx, BodyPrefix(s.Store, customerID)+set+"-")
	if err != nil {
		slog.Warn("body mesh list failed", "error", err)
		return
	}
	keep := bodyObject(s.Store, customerID, key)
	for _, o := range list {
		if o.Key == keep {
			continue
		}
		if err := s.Store.Delete(ctx, o.Key); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.Warn("body mesh delete failed", "error", err)
		}
	}
}

// bodyBuild answers the state of the build of key (building or failed with its reason) and starts it when it is not running:
// none yet, one of another measurement set, a failed one shown for bodyBuildRetry, or one lost after bodyBuildStale.
func (s *Services) bodyBuild(ctx context.Context, p *Principal, have *repository.BodyBuildRow, key string, height float64, girths map[string]float64, sex string, look model.BodyLook) (string, string, error) {
	if have != nil && have.Key == key {
		switch {
		case have.Status == "failed" && time.Since(have.UpdatedAt) < bodyBuildRetry:
			return "failed", have.Reason, nil
		case have.Status == "building" && time.Since(have.RequestedAt) < bodyBuildStale:
			return "building", "", nil
		}
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "body_mesh_day", Max: bodyFitsDay, Window: 24 * time.Hour}); err != nil {
		return "", "", err
	}
	request := map[string]any{"customer_id": p.SelfCustomerID, "key": key, "height_cm": height, "measurements": girths, "sex": sex, "hair": look.Hair, "hair_colour": look.HairColour, "skin_tone": look.SkinTone}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		started, err := repository.QueueBodyBuild(ctx, tx, p.AccountID, p.SelfCustomerID, key, bodyBuildStale, bodyBuildRetry)
		if err != nil || !started {
			return err
		}
		return repository.Enqueue(ctx, tx, kafka.EventBodyMeshRequested, p.SelfCustomerID, request)
	})
	return "building", "", err
}

// bodyMeshResultMsg is body.mesh_result.
type bodyMeshResultMsg struct {
	CustomerID string  `json:"customer_id"`
	Key        string  `json:"key"`
	Status     string  `json:"status"`
	GLBKey     *string `json:"glb_key"`
	Reason     *string `json:"reason"`
}

// bodyBuildKey is a build's key as bodyKey and lookKey make it: 32 and 12 hex digits.
var bodyBuildKey = regexp.MustCompile(`^[0-9a-f]{32}-[0-9a-f]{12}$`)

// bodyScratchKey is where api/segmentation leaves a built mesh: this environment's compute/ folder, one uuid-named file.
func (s *Services) bodyScratchKey(key string) bool {
	rest, ok := strings.CutPrefix(key, s.Store.Prefix()+"/compute/body-")
	id, ok2 := strings.CutSuffix(rest, ".glb")
	return ok && ok2 && validUUID(id) && !strings.ContainsAny(id, "/")
}

// OnBodyMeshResult applies api/segmentation's answer (body.mesh_result). It acts only on the build the customer is waiting
// for: a result whose customer or key is malformed, or for which no building row exists (a replay, a build replaced since,
// a message nobody asked for), changes nothing and touches no file. A finished mesh named outside this environment's
// body-<uuid>.glb scratch files fails the build; a good one is moved from compute/ into the customer's folder, meshes of
// the same measurement set in another look are dropped, and the row goes in the transaction that claims the result.
func (s *Services) OnBodyMeshResult(ctx context.Context, raw json.RawMessage) error {
	var msg bodyMeshResultMsg
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	if !validUUID(msg.CustomerID) || !bodyBuildKey.MatchString(msg.Key) {
		slog.WarnContext(ctx, "body mesh result dropped", "step", "body", "reason", "bad_key")
		return nil
	}
	var waiting bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := repository.GetBodyBuild(ctx, tx, msg.CustomerID)
		waiting = row != nil && row.Key == msg.Key && row.Status == "building"
		return err
	}); err != nil {
		return err
	}
	if !waiting {
		slog.InfoContext(ctx, "body mesh result dropped", "step", "body", "reason", "not_building")
		return nil
	}
	ready, reason := msg.Status == "ready", deref(msg.Reason)
	if ready && (msg.GLBKey == nil || !s.bodyScratchKey(*msg.GLBKey)) {
		slog.WarnContext(ctx, "body mesh refused", "step", "body", "reason", "foreign_key")
		ready, reason = false, "result_rejected"
	}
	if !ready && reason == "" {
		reason = "build_failed"
	}
	if ready {
		object := bodyObject(s.Store, msg.CustomerID, msg.Key)
		if err := s.Store.Copy(ctx, *msg.GLBKey, object); err != nil {
			return err
		}
		if err := s.Store.Delete(ctx, *msg.GLBKey); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.WarnContext(ctx, "body mesh scratch copy not deleted", "step", "body", "error", err)
		}
		s.dropOtherLooksOf(ctx, msg.CustomerID, msg.Key)
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if first, err := s.firstResult(ctx, tx, kafka.EventBodyMeshResult); err != nil || !first {
			return err
		}
		return repository.FinishBodyBuild(ctx, tx, msg.CustomerID, msg.Key, ready, reason)
	})
}

// OnBodyMeshResultFailed fails the build whose result could not be stored.
func (s *Services) OnBodyMeshResultFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg bodyMeshResultMsg
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.FinishBodyBuild(ctx, tx, msg.CustomerID, msg.Key, false, "result_not_applied")
	})
}

// dropBodyMesh deletes the meshes of a deleted session's measurement set unless a session left to the customer still builds the same body.
func (s *Services) dropBodyMesh(ctx context.Context, p *Principal, gone *repository.SessionRow, left []*repository.SessionRow) {
	girths, ok := bodyGirthsOf(gone)
	if !ok {
		return
	}
	set := bodyKey(math.Round(*gone.InputHeightCM*10)/10, girths)
	for _, r := range left {
		if g, ok := bodyGirthsOf(r); ok && bodyKey(math.Round(*r.InputHeightCM*10)/10, g) == set {
			return
		}
	}
	list, err := s.Store.List(ctx, BodyPrefix(s.Store, p.SelfCustomerID)+set+"-")
	if err != nil {
		slog.Warn("body mesh list failed", "error", err)
		return
	}
	for _, o := range list {
		if err := s.Store.Delete(ctx, o.Key); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.Warn("body mesh delete failed", "error", err)
		}
	}
}
