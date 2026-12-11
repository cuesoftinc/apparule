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
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"golang.org/x/sync/singleflight"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// BodyMesher fits a body .glb to a measurement set: api/segmentation's /internal/body-mesh.
type BodyMesher interface {
	BodyMesh(ctx context.Context, request []byte) ([]byte, error)
}

const (
	bodyModelVersion = 2
	bodyModelTTL     = time.Hour
	bodyMeshTimeout  = 150 * time.Second
	bodyScan         = 20
	// bodyFitsDay caps the fits one account starts a day; bodyCallsMin the reads of the body a minute; bodyFitsAtOnce the fits that run at once.
	bodyFitsDay    = 40
	bodyCallsMin   = 30
	bodyFitsAtOnce = 2
)

var bodyFitSlots = make(chan struct{}, bodyFitsAtOnce)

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

var bodyFlights singleflight.Group

// BodyModel is the caller's 3D body (GET /me/body): the glb fitted to their
// newest saved measurements, built once per measurement set and kept in the
// store. status is "no_measurements" until a saved session carries a height
// and a waist with one other girth.
func (s *Services) BodyModel(ctx context.Context, p *Principal) (*model.BodyModel, error) {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "body_mesh", Max: bodyCallsMin, Window: time.Minute}); err != nil {
		return nil, err
	}
	var (
		sessions []*repository.SessionRow
		template *string
		row      repository.BodyLookRow
	)
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if template, row, err = repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID); err != nil {
			return err
		}
		sessions, err = repository.ListSessions(ctx, tx, p.SelfCustomerID, 0, bodyScan)
		return err
	})
	if err != nil {
		return nil, err
	}
	for _, sess := range sessions {
		girths, ok := bodyGirthsOf(sess)
		if !ok {
			continue
		}
		sex := bodySexOf(row.Choice, template, sess.Template)
		look := bodyLookOf(sex, row)
		height := math.Round(*sess.InputHeightCM*10) / 10
		key := bodyKey(height, girths) + "-" + lookKey(sex, look)
		url, err := s.bodyURL(ctx, p, key, height, girths, sex, look)
		if err != nil {
			return nil, err
		}
		at := sess.CreatedAt
		return &model.BodyModel{Status: "ready", ModelURL: url, Key: key, SessionID: sess.ID, MeasuredAt: &at, Sex: sex, Look: look}, nil
	}
	sex := bodySexOf(row.Choice, template, nil)
	return &model.BodyModel{Status: "no_measurements", Sex: sex, Look: bodyLookOf(sex, row)}, nil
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
func (s *Services) dropOtherLooks(ctx context.Context, p *Principal, key string) {
	set, _, _ := strings.Cut(key, "-")
	list, err := s.Store.List(ctx, BodyPrefix(s.Store, p.SelfCustomerID)+set+"-")
	if err != nil {
		slog.Warn("body mesh list failed", "error", err)
		return
	}
	keep := bodyObject(s.Store, p.SelfCustomerID, key)
	for _, o := range list {
		if o.Key == keep {
			continue
		}
		if err := s.Store.Delete(ctx, o.Key); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.Warn("body mesh delete failed", "error", err)
		}
	}
}

// bodyURL signs the build's glb, fitting and storing it first when it has none.
func (s *Services) bodyURL(ctx context.Context, p *Principal, key string, height float64, girths map[string]float64, sex string, look model.BodyLook) (string, error) {
	object := bodyObject(s.Store, p.SelfCustomerID, key)
	have, err := s.bodyExists(ctx, object)
	if err != nil {
		return "", err
	}
	if !have {
		if s.Mesher == nil {
			return "", newErr(http.StatusServiceUnavailable, "body_unavailable", "Your 3D body is not available right now")
		}
		if err := s.take(ctx, p, ratelimit.Rule{Name: "body_mesh_day", Max: bodyFitsDay, Window: 24 * time.Hour}); err != nil {
			return "", err
		}
		_, err, _ := bodyFlights.Do(object, func() (any, error) {
			select {
			case bodyFitSlots <- struct{}{}:
				defer func() { <-bodyFitSlots }()
			default:
				return nil, rateLimited(10*time.Second, "Your 3D body is being built for others; try again shortly")
			}
			fit, cancel := context.WithTimeout(context.WithoutCancel(ctx), bodyMeshTimeout)
			defer cancel()
			request, _ := json.Marshal(map[string]any{"height_cm": height, "measurements": girths, "sex": sex, "hair": look.Hair, "hair_colour": look.HairColour, "skin_tone": look.SkinTone})
			glb, err := s.Mesher.BodyMesh(fit, request)
			if err != nil {
				return nil, err
			}
			if err := s.Store.Put(fit, object, glb, "model/gltf-binary"); err != nil {
				return nil, err
			}
			s.dropOtherLooks(fit, p, key)
			return nil, nil
		})
		var apiErr *Error
		if errors.As(err, &apiErr) {
			return "", apiErr
		}
		if err != nil {
			return "", newErr(http.StatusBadGateway, "body_unavailable", "Your 3D body could not be built right now")
		}
	}
	return s.Store.SignedURL(ctx, object, bodyModelTTL)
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
