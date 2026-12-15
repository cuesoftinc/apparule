// Package tagging reads a post's pictures and caption into the controlled
// vocabulary the Discover chips filter on (ruling R120): who the look is cut
// for (women, men, unisex) and its garment, occasion and fabric.
package tagging

import "slices"

// Vocabulary is the controlled set of words a post is tagged with.
type Vocabulary struct {
	Audience []string `json:"audience"`
	Garment  []string `json:"garment"`
	Occasion []string `json:"occasion"`
	Fabric   []string `json:"fabric"`
}

// Words is the vocabulary the model may answer from and the chips offer.
var Words = Vocabulary{
	Audience: []string{"women", "men", "unisex"},
	Garment:  []string{"dress", "gown", "suit", "agbada", "kaftan", "skirt", "blouse", "trousers", "jacket", "coat", "jumpsuit", "top", "shirt", "two-piece", "headwear", "shoes", "bag", "accessories"},
	Occasion: []string{"wedding", "bridal", "traditional", "evening", "casual", "office", "party"},
	Fabric:   []string{"ankara", "aso-oke", "lace", "silk", "denim", "leather", "cotton", "linen", "adire"},
}

// MaxTags is how many garment, occasion and fabric words one suggestion carries.
const MaxTags = 6

// Descriptive is every word that is not an audience word.
func (v Vocabulary) Descriptive() []string {
	out := slices.Concat(v.Garment, v.Occasion, v.Fabric)
	return out
}

// IsAudience reports whether tag is one of the audience words.
func IsAudience(tag string) bool { return slices.Contains(Words.Audience, tag) }

// HasAudience reports whether tags already carry an audience word.
func HasAudience(tags []string) bool { return slices.ContainsFunc(tags, IsAudience) }

// Result is what the tagger read: an audience word (empty when unsure) and
// the garment, occasion and fabric words, in the vocabulary only.
type Result struct {
	Audience string   `json:"audience"`
	Tags     []string `json:"tags"`
}

// Empty reports whether nothing was read.
func (r Result) Empty() bool { return r.Audience == "" && len(r.Tags) == 0 }

// Words returns the audience word first, then the tags.
func (r Result) Words() []string {
	var out []string
	if r.Audience != "" {
		out = append(out, r.Audience)
	}
	return append(out, r.Tags...)
}

// Merge adds the result's words to what the poster typed, never replacing or
// reordering a word they gave; an audience word the poster typed wins over
// the model's, and a word is added once. The model's audience word is always
// added to a post that has none, even past max, since Discover's Women and
// Men chips read it; its other words stop at max.
func Merge(typed []string, r Result, max int) []string {
	out := slices.Clone(typed)
	if out == nil {
		out = []string{}
	}
	hasAudience := HasAudience(out)
	for _, w := range r.Words() {
		if slices.Contains(out, w) || (IsAudience(w) && hasAudience) || (!IsAudience(w) && len(out) >= max) {
			continue
		}
		out = append(out, w)
	}
	return out
}
