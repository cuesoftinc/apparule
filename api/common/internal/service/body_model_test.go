package service

import (
	"context"
	"strings"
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
func (m *memStore) List(_ context.Context, prefix string) ([]storage.Object, error) {
	var out []storage.Object
	for k := range m.objects {
		if strings.HasPrefix(k, prefix) {
			out = append(out, storage.Object{Key: k})
		}
	}
	return out, nil
}
func (m *memStore) Delete(_ context.Context, k string) error { delete(m.objects, k); return nil }
func (m *memStore) Put(_ context.Context, k string, d []byte, _ string) error {
	m.objects[k] = d
	return nil
}
func (m *memStore) SignedURL(_ context.Context, k string, _ time.Duration) (string, error) {
	return "https://signed/" + k, nil
}

var plainLook = model.BodyLook{Hair: "bob", HairColour: "black", SkinTone: "medium"}

var ada = &Principal{AccountID: "a", SelfCustomerID: "cust-ada"}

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

func TestDeletingASessionKeepsTheMeshWhileAnotherSessionBuildsTheSameBody(t *testing.T) {
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st}
	ms := []model.Measurement{{Name: "waist", ValueCM: 70}, {Name: "hip", ValueCM: 90}}
	key := bodyKey(170, map[string]float64{"waist": 70, "hip": 90}) + "-" + lookKey("women", plainLook)
	object := bodyObject(st, "cust-ada", key)
	st.objects[object] = []byte("glb")
	s.dropBodyMesh(context.Background(), ada, session(170, ms...), []*repository.SessionRow{session(170, ms...)})
	if _, ok := st.objects[object]; !ok {
		t.Fatal("the mesh went while a session still needs it")
	}
	s.dropBodyMesh(context.Background(), ada, session(170, ms...), nil)
	if len(st.objects) != 0 {
		t.Fatalf("left %v", st.objects)
	}
}

func TestAnotherLookIsAnotherBodyAndTheOldBuildGoes(t *testing.T) {
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st}
	g := map[string]float64{"waist": 70, "hip": 90}
	set := bodyKey(170, g)
	afro := model.BodyLook{Hair: "afro", HairColour: "black", SkinTone: "deep"}
	a, b := set+"-"+lookKey("women", plainLook), set+"-"+lookKey("women", afro)
	if a == b || a == set+"-"+lookKey("men", plainLook) {
		t.Fatal("the key ignores the look or the sex")
	}
	st.objects[bodyObject(st, "cust-ada", a)] = []byte("glb")
	st.objects[bodyObject(st, "cust-ada", b)] = []byte("glb")
	s.dropOtherLooksOf(context.Background(), "cust-ada", b)
	if _, ok := st.objects[bodyObject(st, "cust-ada", b)]; !ok || len(st.objects) != 1 {
		t.Fatalf("objects %v", st.objects)
	}
}
