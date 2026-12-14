package storage

import (
	"context"
	"slices"
	"testing"
)

type memStore struct {
	Store
	objects map[string]bool
	copies  []string
}

func (m *memStore) Prefix() string { return "apparule/test" }

func (m *memStore) Copy(_ context.Context, src, dst string) error {
	if !m.objects[src] {
		return ErrMissing
	}
	m.copies = append(m.copies, dst)
	m.objects[dst] = true
	return nil
}

func (m *memStore) Delete(_ context.Context, key string) error {
	delete(m.objects, key)
	return nil
}

func TestLadderKeys(t *testing.T) {
	if got := VariantKey("a/media/p/0.jpg", 640); got != "a/media/p/0.w640.webp" {
		t.Fatalf("VariantKey = %q", got)
	}
	if master, ok := MasterOf("a/media/p/0.w640.webp"); !ok || master != "a/media/p/0.jpg" {
		t.Fatalf("MasterOf = %q %v", master, ok)
	}
	if _, ok := MasterOf("a/media/p/0.jpg"); ok {
		t.Fatal("a master is not a rung")
	}
	s := &memStore{}
	for key, want := range map[string]bool{
		"apparule/test/tmp/post_media/p/t/0.jpg":   true,
		"apparule/test/media/p/0.jpg":              true,
		"apparule/test/media/avatars/m.jpg":        true,
		"apparule/test/attachments/r/a.jpg":        true,
		"apparule/test/tmp/capture/s/t/front.jpg":  false,
		"apparule/test/captures/s/front.jpg":       false,
		"apparule/test/media/video/p/poster.jpg":   false,
		"apparule/test/media/tryon-render/a/r.jpg": false,
		"apparule/test/media/p/0.w640.webp":        false,
		"other/media/p/0.jpg":                      false,
	} {
		if got := Laddered(s, key); got != want {
			t.Errorf("Laddered(%q) = %v, want %v", key, got, want)
		}
	}
}

func TestLadderCopiesTheRungsBeforeTheMasterAndSkipsMissingOnes(t *testing.T) {
	inner := &memStore{objects: map[string]bool{
		"apparule/test/tmp/post_media/p/t/0.jpg":       true,
		"apparule/test/tmp/post_media/p/t/0.w320.webp": true,
		"apparule/test/tmp/post_media/p/t/0.w640.webp": true,
	}}
	l := withLadder(inner)
	if err := l.Copy(context.Background(), "apparule/test/tmp/post_media/p/t/0.jpg", "apparule/test/media/p/0.jpg"); err != nil {
		t.Fatal(err)
	}
	want := []string{"apparule/test/media/p/0.w320.webp", "apparule/test/media/p/0.w640.webp", "apparule/test/media/p/0.jpg"}
	if !slices.Equal(inner.copies, want) {
		t.Fatalf("copies = %v, want %v", inner.copies, want)
	}
	if err := l.Delete(context.Background(), "apparule/test/media/p/0.jpg"); err != nil {
		t.Fatal(err)
	}
	for _, k := range want {
		if inner.objects[k] {
			t.Fatalf("%s survived its master's deletion", k)
		}
	}
}

func TestLadderLeavesACaptureAlone(t *testing.T) {
	inner := &memStore{objects: map[string]bool{"apparule/test/tmp/capture/s/t/front.jpg": true}}
	if err := withLadder(inner).Copy(context.Background(), "apparule/test/tmp/capture/s/t/front.jpg", "apparule/test/captures/s/front.jpg"); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(inner.copies, []string{"apparule/test/captures/s/front.jpg"}) {
		t.Fatalf("copies = %v", inner.copies)
	}
}

func TestParseVariantsKeepsOnlyLadderWidths(t *testing.T) {
	if got := parseVariants("1080, 320,640,320,999,x"); !slices.Equal(got, []int{320, 640, 1080}) {
		t.Fatalf("parseVariants = %v", got)
	}
	if got := parseVariants(""); got != nil {
		t.Fatalf("an empty record names no copy, got %v", got)
	}
}

type recordingStore struct {
	memStore
	reads int
}

func (r *recordingStore) Variants(context.Context, string) ([]int, error) {
	r.reads++
	return []int{320}, nil
}

func TestVariantsReadThroughTheWrappersAndCache(t *testing.T) {
	inner := &recordingStore{memStore: memStore{objects: map[string]bool{}}}
	s := cached(withLadder(inner))
	for range 3 {
		got, err := Variants(context.Background(), s, "apparule/test/media/p/0.jpg")
		if err != nil || !slices.Equal(got, []int{320}) {
			t.Fatalf("Variants = %v %v", got, err)
		}
	}
	if inner.reads != 1 {
		t.Fatalf("a record is read once and reused, read %d times", inner.reads)
	}
	if got, _ := Variants(context.Background(), &memStore{}, "k"); got != nil {
		t.Fatalf("a store without records offers none, got %v", got)
	}
}
