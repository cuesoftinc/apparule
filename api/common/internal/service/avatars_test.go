package service

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

type signerStore struct {
	storage.Store
	fail bool
}

func (s signerStore) SignedURL(_ context.Context, k string, _ time.Duration) (string, error) {
	if s.fail {
		return "", errors.New("no signer")
	}
	return "https://signed.test/" + k, nil
}

func ptr(s string) *string { return &s }

func TestSignAvatarsSignsKeysAndLeavesURLsAlone(t *testing.T) {
	svc := &Services{Store: signerStore{}}
	shared := &model.PostDesigner{Username: "a", AvatarURL: ptr("seed/a.jpg")}
	in := model.Page[model.Post]{Items: []model.Post{{Designer: *shared}, {Designer: model.PostDesigner{AvatarURL: ptr("https://lh3.googleusercontent.com/p")}}, {}}}
	out := svc.SignAvatars(context.Background(), in).(model.Page[model.Post])
	if got := *out.Items[0].Designer.AvatarURL; got != "https://signed.test/seed/a.jpg" {
		t.Fatalf("first designer %q", got)
	}
	if got := *out.Items[1].Designer.AvatarURL; got != "https://lh3.googleusercontent.com/p" {
		t.Fatalf("an absolute URL changed to %q", got)
	}
	if out.Items[2].Designer.AvatarURL != nil {
		t.Fatal("a missing avatar appeared")
	}
	if *in.Items[0].Designer.AvatarURL != "seed/a.jpg" {
		t.Fatal("signing rewrote the value it was given")
	}

	// a pointer, a map of values and an interface value, as handlers pass them
	ptrOut := svc.SignAvatars(context.Background(), shared).(*model.PostDesigner)
	if *ptrOut.AvatarURL != "https://signed.test/seed/a.jpg" || *shared.AvatarURL != "seed/a.jpg" {
		t.Fatalf("pointer: %q, original %q", *ptrOut.AvatarURL, *shared.AvatarURL)
	}
	m := svc.SignAvatars(context.Background(), map[string]any{"designer": *shared, "n": 3}).(map[string]any)
	if got := *m["designer"].(model.PostDesigner).AvatarURL; got != "https://signed.test/seed/a.jpg" {
		t.Fatalf("map value %q", got)
	}
}

func TestSignAvatarsNullsAKeyItCannotSign(t *testing.T) {
	svc := &Services{Store: signerStore{fail: true}}
	out := svc.SignAvatars(context.Background(), &model.PostDesigner{AvatarURL: ptr("seed/a.jpg")}).(*model.PostDesigner)
	if out.AvatarURL != nil {
		t.Fatalf("avatar %q, want null", *out.AvatarURL)
	}
}

func TestSignAvatarsIgnoresTypesWithoutAvatars(t *testing.T) {
	svc := &Services{Store: signerStore{}}
	v := map[string]int{"a": 1}
	if got := svc.SignAvatars(context.Background(), v).(map[string]int); got["a"] != 1 {
		t.Fatal("value changed")
	}
	if got := (*Services)(nil).SignAvatars(context.Background(), v); got == nil {
		t.Fatal("nil services dropped the value")
	}
}
