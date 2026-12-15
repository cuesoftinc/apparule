package service

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func sp(s string) *string { return &s }

// Every generated picture of the person (the Measure portrait, a Try On picture and
// the fitted 3D body) is dressed for the body the account chose in Settings > Body:
// a man is never sent the women's base clothing, whatever the templates say.
func TestRenderWearerFollowsTheBodyChoice(t *testing.T) {
	for _, c := range []struct {
		name                      string
		choice, template, session *string
		want                      string
	}{
		{"man over a women's profile", sp("men"), sp("women"), sp("women"), "male"},
		{"man with no profile", sp("men"), nil, nil, "male"},
		{"woman over a men's profile", sp("women"), sp("men"), sp("men"), "female"},
		{"never chose, men's profile", nil, sp("men"), nil, "male"},
		{"never chose, men's session", nil, nil, sp("men"), "male"},
		{"never chose, women's profile", nil, sp("women"), sp("men"), "female"},
		{"unisex body wears no set, its own photo as taken", sp("neutral"), sp("men"), sp("men"), "unisex"},
		{"nothing known", nil, nil, nil, "female"},
	} {
		t.Run(c.name, func(t *testing.T) {
			if got := portraitWearer(c.choice, c.template, c.session); got != c.want {
				t.Fatalf("portrait wearer = %q, want %q", got, c.want)
			}
			sex := bodySexOf(c.choice, c.template, c.session)
			if sex == "men" && c.want != "male" || sex == "women" && c.want != "female" {
				t.Fatalf("the 3D body is %q but the portrait wears %q", sex, c.want)
			}
			// A Try On garment that names no wearer is cut for the same body unless the account chose the unisex body.
			if c.choice == nil || *c.choice != "neutral" {
				if got := wearerFor(&repository.Garment3DRow{}, wearerTemplateOf(c.choice, c.session)); c.choice != nil && got != c.want {
					t.Fatalf("try-on wearer = %q, want %q", got, c.want)
				}
			}
		})
	}
}

// A request built without a wearer, or with a men's body and the women's clothing, fails here before the worker sees it.
func TestRenderRequestsCarryTheWearer(t *testing.T) {
	for _, choice := range []string{"men", "women", "neutral"} {
		person := &renderPerson{Kind: "photo", Key: "k", Version: "v", Wearer: portraitWearer(sp(choice), nil, nil)}
		// A Try On picture is cut for the garment's wearer (choosePerson), never the portrait's.
		shopper := &renderPerson{Kind: "photo", Key: "k", Version: "v", Wearer: wearerFor(&repository.Garment3DRow{}, wearerTemplateOf(sp(choice), nil))}
		for name, req := range map[string]map[string]any{
			"portrait": portraitRequest("job", "acct", person),
			"try_on":   renderRequest("job", "acct", "post", shopper, "img", "g.glb", RenderInput{}, nil),
		} {
			w, ok := req["wearer"].(string)
			if !ok || (w != "male" && w != "female" && (name != "portrait" || w != "unisex")) {
				t.Fatalf("%s for %s: wearer %v", name, choice, req["wearer"])
			}
			if choice == "men" && w != "male" {
				t.Fatalf("%s for a man asks for the %s clothing", name, w)
			}
		}
	}
}

// The portrait hash moves when the body choice moves, and every portrait made in the old
// clothing (drawn as a dress) is stale, so it is drawn again.
func TestPortraitHashFollowsTheWearerAndItsClothing(t *testing.T) {
	old := func(p *renderPerson) string {
		h := sha256.New()
		fmt.Fprintf(h, "v1\nportrait\nkey=%s\nversion=%s\nwearer=%s\n", p.Key, p.Version, p.Wearer)
		return hex.EncodeToString(h.Sum(nil))
	}
	man := &renderPerson{Key: "k", Version: "v", Wearer: "male"}
	woman := &renderPerson{Key: "k", Version: "v", Wearer: "female"}
	if portraitVariantHash(man) == portraitVariantHash(woman) {
		t.Fatal("changing the body choice keeps the old portrait")
	}
	for _, p := range []*renderPerson{man, woman} {
		if portraitVariantHash(p) == old(p) {
			t.Fatalf("a %s portrait in the old clothing is still current", p.Wearer)
		}
	}
}
