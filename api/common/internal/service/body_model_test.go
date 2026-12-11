package service

import (
	"context"
	"encoding/json"
	"errors"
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

type countingMesher struct {
	calls   int
	err     error
	request []byte
}

func (c *countingMesher) BodyMesh(_ context.Context, request []byte) ([]byte, error) {
	c.calls++
	c.request = request
	return []byte("glb"), c.err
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
		url, err := s.bodyURL(context.Background(), ada, bodyKey(170, g), 170, g, "women", plainLook)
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
	_, err := s.bodyURL(context.Background(), ada, "k", 170, g, "women", plainLook)
	var e *Error
	if !errors.As(err, &e) || e.Status != 502 || len(st.objects) != 0 {
		t.Fatalf("err %v objects %v", err, st.objects)
	}
}

func TestAMeshLivesUnderItsCustomerAndNeverUnderAnother(t *testing.T) {
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st, Mesher: &countingMesher{}}
	g := map[string]float64{"waist": 70, "hip": 90}
	bob := &Principal{AccountID: "b", SelfCustomerID: "cust-bob"}
	for _, p := range []*Principal{ada, bob} {
		if _, err := s.bodyURL(context.Background(), p, "k", 170, g, "women", plainLook); err != nil {
			t.Fatal(err)
		}
	}
	if _, ok := st.objects["p/bodies/cust-ada/k.glb"]; !ok || len(st.objects) != 2 {
		t.Fatalf("objects %v", st.objects)
	}
}

func TestOnlyTwoFitsRunAtOnce(t *testing.T) {
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st, Mesher: &countingMesher{}}
	for range bodyFitsAtOnce {
		bodyFitSlots <- struct{}{}
	}
	defer func() {
		for range bodyFitsAtOnce {
			<-bodyFitSlots
		}
	}()
	_, err := s.bodyURL(context.Background(), ada, "busy", 170, map[string]float64{"waist": 70, "hip": 90}, "women", plainLook)
	var e *Error
	if !errors.As(err, &e) || e.Status != 429 || len(st.objects) != 0 {
		t.Fatalf("err %v", err)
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

func TestTheBodyTakesTheAccountsChoiceThenTheCustomersTemplateThenTheSessionsThenNeutral(t *testing.T) {
	for _, c := range []struct {
		choice, template, session *string
		want                      string
	}{
		{str("women"), str("men"), str("men"), "women"},
		{str("men"), str("women"), nil, "men"},
		{str("neutral"), str("women"), str("women"), "neutral"},
		{str("other"), str("men"), nil, "men"},
		{nil, str("men"), str("women"), "men"},
		{nil, str("women"), nil, "women"},
		{nil, nil, str("men"), "men"},
		{nil, nil, nil, "neutral"},
		{nil, str("other"), nil, "neutral"},
	} {
		if got := bodySexOf(c.choice, c.template, c.session); got != c.want {
			t.Errorf("choice %v template %v session %v: got %s want %s", c.choice, c.template, c.session, got, c.want)
		}
	}
}

func TestTheWearerFollowsAWomanOrManChoiceAndElseTheSessionsTemplate(t *testing.T) {
	for _, c := range []struct {
		choice, session *string
		want            string
	}{
		{str("men"), str("women"), "male"},
		{str("women"), str("men"), "female"},
		{str("neutral"), str("men"), "male"},
		{nil, str("men"), "male"},
		{nil, nil, "female"},
	} {
		if got := wearerFromTemplate(wearerTemplateOf(c.choice, c.session)); got != c.want {
			t.Errorf("choice %v session %v: got %s want %s", c.choice, c.session, got, c.want)
		}
	}
}

func TestAMansChestIsFittedAsAMansBodyNotAWomans(t *testing.T) {
	m := &countingMesher{}
	s := &Services{Store: &memStore{objects: map[string][]byte{}}, Mesher: m}
	sess := session(180, model.Measurement{Name: "chest", ValueCM: 100}, model.Measurement{Name: "waist", ValueCM: 84})
	g, ok := bodyGirthsOf(sess)
	if !ok {
		t.Fatal("no body")
	}
	sex := bodySexOf(nil, str("men"), sess.Template)
	if _, err := s.bodyURL(context.Background(), ada, "k", 180, g, sex, bodyLookOf(sex, repository.BodyLookRow{})); err != nil {
		t.Fatal(err)
	}
	var sent struct {
		Sex  string `json:"sex"`
		Hair string `json:"hair"`
		Skin string `json:"skin_tone"`
	}
	if err := json.Unmarshal(m.request, &sent); err != nil || sent.Sex != "men" || sent.Hair != "low_cut" || sent.Skin != "medium" {
		t.Fatalf("sent %s %v", m.request, err)
	}
}

func TestTheLookDefaultsFromTheSexAndAColourMustSuitTheStyle(t *testing.T) {
	if l := bodyLookOf("women", repository.BodyLookRow{}); l.Hair != "bob" || l.HairColour != "black" || l.SkinToneChosen {
		t.Fatalf("women %+v", l)
	}
	if l := bodyLookOf("men", repository.BodyLookRow{}); l.Hair != "low_cut" {
		t.Fatalf("men %+v", l)
	}
	if l := bodyLookOf("neutral", repository.BodyLookRow{}); l.Hair != "crop" {
		t.Fatalf("neutral %+v", l)
	}
	wrap := bodyLookOf("women", repository.BodyLookRow{Hair: str("hijab"), HairColour: str("auburn"), SkinTone: str("deep")})
	if wrap.HairColour != "ivory" || wrap.SkinTone != "deep" || !wrap.SkinToneChosen {
		t.Fatalf("wrap %+v", wrap)
	}
	if l := bodyLookOf("women", repository.BodyLookRow{Hair: str("hijab"), HairColour: str("navy")}); l.HairColour != "navy" {
		t.Fatalf("a wrap keeps its fabric %+v", l)
	}
	if l := bodyLookOf("men", repository.BodyLookRow{Hair: str("fade"), HairColour: str("navy")}); l.HairColour != "black" {
		t.Fatalf("hair keeps no fabric %+v", l)
	}
}

func TestOnlyKnownLooksAreStored(t *testing.T) {
	if err := validBodyLook(model.BodyLookInput{Hair: str("locs"), HairColour: str("burgundy"), SkinTone: str("ebony")}); err != nil {
		t.Fatal(err)
	}
	for _, in := range []model.BodyLookInput{{Hair: str("mohawk")}, {HairColour: str("green")}, {SkinTone: str("orange")}} {
		var e *Error
		if err := validBodyLook(in); !errors.As(err, &e) || e.Status != 422 {
			t.Fatalf("%+v accepted: %v", in, err)
		}
	}
}

func TestAnotherLookIsAnotherBodyAndTheOldBuildGoes(t *testing.T) {
	m := &countingMesher{}
	st := &memStore{objects: map[string][]byte{}}
	s := &Services{Store: st, Mesher: m}
	g := map[string]float64{"waist": 70, "hip": 90}
	set := bodyKey(170, g)
	afro := model.BodyLook{Hair: "afro", HairColour: "black", SkinTone: "deep"}
	a, b := set+"-"+lookKey("women", plainLook), set+"-"+lookKey("women", afro)
	if a == b || a == set+"-"+lookKey("men", plainLook) {
		t.Fatal("the key ignores the look or the sex")
	}
	if _, err := s.bodyURL(context.Background(), ada, a, 170, g, "women", plainLook); err != nil {
		t.Fatal(err)
	}
	if _, err := s.bodyURL(context.Background(), ada, b, 170, g, "women", afro); err != nil {
		t.Fatal(err)
	}
	if m.calls != 2 || len(st.objects) != 1 {
		t.Fatalf("fits %d objects %v", m.calls, st.objects)
	}
	if _, ok := st.objects[bodyObject(st, "cust-ada", b)]; !ok {
		t.Fatalf("the new build is gone: %v", st.objects)
	}
}
