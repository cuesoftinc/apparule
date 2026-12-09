package service

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

type memStore struct {
	storage.Store
	objects map[string][]byte
}

func (m *memStore) Prefix() string { return "p" }
func (m *memStore) Get(_ context.Context, k string) ([]byte, error) {
	if v, ok := m.objects[k]; ok {
		return v, nil
	}
	return nil, storage.ErrMissing
}
func (m *memStore) Put(_ context.Context, k string, d []byte, _ string) error {
	m.objects[k] = d
	return nil
}
func (m *memStore) SignedURL(_ context.Context, k string, _ time.Duration) (string, error) {
	return "https://signed/" + k, nil
}

type countingMesher struct {
	calls int
	err   error
}

func (c *countingMesher) BodyMesh(context.Context, []byte) ([]byte, error) {
	c.calls++
	return []byte("glb"), c.err
}

func session(height float64, ms ...model.Measurement) *repository.SessionRow {
	r := &repository.SessionRow{}
	r.InputHeightCM = &height
	r.Measurements = ms
	return r
}

func TestABodyNeedsAHeightAWaistAndOneOtherGirth(t *testing.T) {
	if _, ok := bodyGirthsOf(session(170, model.Measurement{Name: "waist", ValueCM: 70})); ok {
		t.Fatal("a waist alone is not a body")
	}
	g, ok := bodyGirthsOf(session(170, model.Measurement{Name: "chest", ValueCM: 100.04}, model.Measurement{Name: "waist", ValueCM: 80}, model.Measurement{Name: "shoulder", ValueCM: 44}))
	if !ok || g["bust"] != 100 || g["waist"] != 80 || len(g) != 2 {
		t.Fatalf("girths %v %v", g, ok)
	}
	if _, ok := bodyGirthsOf(session(40, model.Measurement{Name: "waist", ValueCM: 70}, model.Measurement{Name: "hip", ValueCM: 90})); ok {
		t.Fatal("an impossible height is not a body")
	}
}

func TestTheKeyFollowsTheMeasurementSetOnly(t *testing.T) {
	a := bodyKey(170, map[string]float64{"waist": 70, "hip": 90})
	if a != bodyKey(170, map[string]float64{"hip": 90, "waist": 70}) || a == bodyKey(171, map[string]float64{"waist": 70, "hip": 90}) {
		t.Fatal("key")
	}
}

func TestAMeasurementSetIsFittedOnceAndThenServedFromTheStore(t *testing.T) {
	m := &countingMesher{}
	s := &Services{Store: &memStore{objects: map[string][]byte{}}, Mesher: m}
	g := map[string]float64{"waist": 70, "hip": 90}
	for range 3 {
		url, err := s.bodyURL(context.Background(), bodyKey(170, g), 170, g)
		if err != nil || url == "" {
			t.Fatalf("url %q %v", url, err)
		}
	}
	if m.calls != 1 {
		t.Fatalf("fitted %d times", m.calls)
	}
}

func TestAFailedFitIsABadGatewayAndStoresNothing(t *testing.T) {
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st, Mesher: &countingMesher{err: errors.New("down")}}
	g := map[string]float64{"waist": 70, "hip": 90}
	_, err := s.bodyURL(context.Background(), "k", 170, g)
	var e *Error
	if !errors.As(err, &e) || e.Status != 502 || len(st.objects) != 0 {
		t.Fatalf("err %v objects %v", err, st.objects)
	}
}
