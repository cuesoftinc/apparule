package localseed

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func garmentRun(t *testing.T, dir string) *run {
	t.Helper()
	return &run{o: Options{GarmentsDir: dir}, prefix: "p", posts: map[string]*postState{
		"a": {id: "id-a", spec: &SpecPost{Key: "gown"}},
		"b": {id: "id-b", spec: &SpecPost{Key: "coat"}},
	}}
}

func TestLoadGarmentsReadsOnlyThePostsThatHaveOne(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "gown.glb"), []byte("glb"), 0o600)
	os.WriteFile(filepath.Join(dir, "gown.json"), []byte(`{"wearer":"female","colour":"#b8592f"}`), 0o600)
	gs, err := garmentRun(t, dir).loadGarments()
	if err != nil || len(gs) != 1 {
		t.Fatalf("got %d garments, err %v", len(gs), err)
	}
	if gs[0].key != "p/media/garment3d/id-a/gown-"+hashOf("glb")+".glb" || gs[0].wearer != "female" || gs[0].colour != "#b8592f" {
		t.Fatalf("unexpected seed %+v", gs[0])
	}
}

func TestLoadGarmentsRefusesBadMeta(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "gown.glb"), []byte("glb"), 0o600)
	os.WriteFile(filepath.Join(dir, "gown.json"), []byte(`{"wearer":"robot","colour":"red"}`), 0o600)
	if _, err := garmentRun(t, dir).loadGarments(); err == nil || !strings.Contains(err.Error(), "not valid") {
		t.Fatalf("want a validity error, got %v", err)
	}
	os.Remove(filepath.Join(dir, "gown.json"))
	if _, err := garmentRun(t, dir).loadGarments(); err == nil {
		t.Fatal("a glb without its json must fail")
	}
}

func TestLoadGarmentsOffWithoutADir(t *testing.T) {
	if gs, err := garmentRun(t, "").loadGarments(); err != nil || gs != nil {
		t.Fatalf("got %v, %v", gs, err)
	}
}

func hashOf(glb string) string {
	sum := sha256.Sum256([]byte(glb))
	return hex.EncodeToString(sum[:6])
}

// A re-seed with a re-textured glb is a new key, so a new URL: the phone keeps glbs by URL path
// (local_glb.dart) and would otherwise show the old garment. The same bytes keep their key.
func TestGarmentKeyChangesWithTheGlb(t *testing.T) {
	r := garmentRun(t, "")
	st := r.posts["a"]
	first, again, retextured := r.garmentKey(st, []byte("glb v1")), r.garmentKey(st, []byte("glb v1")), r.garmentKey(st, []byte("glb v2"))
	if first != again {
		t.Fatalf("same glb, two keys: %s, %s", first, again)
	}
	if first == retextured {
		t.Fatalf("a re-textured glb kept its key %s", first)
	}
	if !strings.HasPrefix(first, r.garmentDir(st.id)+"gown-") {
		t.Fatalf("key %s is outside the post's garment folder", first)
	}
}

// Removal finds a seeded garment by its post's folder, whichever hash its key carries.
func TestSeedGarmentObjectsListsThePostsFolder(t *testing.T) {
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	var post *SpecPost
	for i := range spec.Posts {
		if spec.Posts[i].Seedable() {
			post = &spec.Posts[i]
			break
		}
	}
	if post == nil {
		t.Skip("the spec has no seedable post")
	}
	store := newStore()
	r := &run{ctx: context.Background(), prefix: store.Prefix()}
	st := &postState{id: seedID("post", post.Key), spec: post}
	kept := r.garmentKey(st, []byte("glb v1"))
	store.Put(r.ctx, kept, []byte("glb v1"), "model/gltf-binary")
	store.Put(r.ctx, store.Prefix()+"/media/other/0.jpg", []byte("jpg"), "image/jpeg")
	keys, err := r.seedGarmentObjects(store)
	if err != nil || len(keys) != 1 || keys[0] != kept {
		t.Fatalf("got %v, %v; want [%s]", keys, err, kept)
	}
}
