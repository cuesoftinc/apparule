package service

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"testing"
)

// A picture of a body made before the stand-in (the drawn mannequin dressed) is
// another variant, so it is made again; a picture of a photo keeps its name, so
// nobody's photo picture is paid for twice.
func TestBodyPicturesMadeBeforeTheStandInAreLeftBehind(t *testing.T) {
	old := func(p *renderPerson) string {
		h := sha256.New()
		fmt.Fprintf(h, "v1\nperson=%s\nkey=%s\nversion=%s\nlook=%s\npost=%s\ngarment=%s\nfabric=%s\ncolour=%s\n",
			p.Kind, p.Key, p.Version, lookID(p.Look), "post", "g.glb", "", "")
		return hex.EncodeToString(h.Sum(nil))
	}
	photo := &renderPerson{Kind: "photo", Key: "front.jpg", Version: "a1"}
	if got := renderVariantHash(photo, "post", "g.glb", nil, nil); got != old(photo) {
		t.Fatalf("a photo picture changed its name: %s", got)
	}
	body := &renderPerson{Kind: "body", Key: "168|92|74|100", Look: map[string]any{"sex": "male", "hair": "low_cut", "hair_colour": "black", "skin_tone": "deep"}}
	if got := renderVariantHash(body, "post", "g.glb", nil, nil); got == old(body) {
		t.Fatal("a body picture of the drawn mannequin is still current")
	}
}
