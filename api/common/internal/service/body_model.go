package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"golang.org/x/sync/singleflight"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// BodyMesher fits a body .glb to a measurement set: api/segmentation's /internal/body-mesh.
type BodyMesher interface {
	BodyMesh(ctx context.Context, request []byte) ([]byte, error)
}

const (
	bodyModelVersion = 1
	bodyModelTTL     = time.Hour
	bodyMeshTimeout  = 150 * time.Second
	bodyScan         = 20
)

// bodyGirths are the measurements the fitted body is shaped by (the chest stands for the bust).
var bodyGirths = map[string]string{"bust": "bust", "chest": "bust", "waist": "waist", "hip": "hip"}

var bodyFlights singleflight.Group

// BodyModel is the caller's 3D body (GET /me/body): the glb fitted to their
// newest saved measurements, built once per measurement set and kept in the
// store. status is "no_measurements" until a saved session carries a height
// and a waist with one other girth.
func (s *Services) BodyModel(ctx context.Context, p *Principal) (*model.BodyModel, error) {
	var sessions []*repository.SessionRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		sessions, err = repository.ListSessions(ctx, tx, p.SelfCustomerID, 0, bodyScan)
		return err
	})
	if err != nil {
		return nil, err
	}
	for _, row := range sessions {
		girths, ok := bodyGirthsOf(row)
		if !ok {
			continue
		}
		height := math.Round(*row.InputHeightCM*10) / 10
		key := bodyKey(height, girths)
		url, err := s.bodyURL(ctx, key, height, girths)
		if err != nil {
			return nil, err
		}
		at := row.CreatedAt
		return &model.BodyModel{Status: "ready", ModelURL: url, Key: key, SessionID: row.ID, MeasuredAt: &at}, nil
	}
	return &model.BodyModel{Status: "no_measurements"}, nil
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

// bodyURL signs the measurement set's glb, fitting and storing it first when this set has none.
func (s *Services) bodyURL(ctx context.Context, key string, height float64, girths map[string]float64) (string, error) {
	object := s.Store.Prefix() + "/bodies/" + key + ".glb"
	if _, err := s.Store.Get(ctx, object); err != nil {
		if !errors.Is(err, storage.ErrMissing) {
			return "", err
		}
		if s.Mesher == nil {
			return "", newErr(http.StatusServiceUnavailable, "body_unavailable", "Your 3D body is not available right now")
		}
		_, err, _ := bodyFlights.Do(key, func() (any, error) {
			request, _ := json.Marshal(map[string]any{"height_cm": height, "measurements": girths})
			glb, err := s.Mesher.BodyMesh(context.WithoutCancel(ctx), request)
			if err != nil {
				return nil, err
			}
			return nil, s.Store.Put(context.WithoutCancel(ctx), object, glb, "model/gltf-binary")
		})
		if err != nil {
			return "", newErr(http.StatusBadGateway, "body_unavailable", "Your 3D body could not be built right now")
		}
	}
	return s.Store.SignedURL(ctx, object, bodyModelTTL)
}
