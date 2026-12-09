package localseed

import (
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
	if gs[0].key != "p/media/garment3d/id-a/gown.glb" || gs[0].wearer != "female" || gs[0].colour != "#b8592f" {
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
