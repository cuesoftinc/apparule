// Package email draws every Apparule email from one layout: the HTML shell, the plain-text twin, the brand lines and the
// design tokens in this folder. api/commerce reads the same files (notify/layout.py), and golden/ holds what both must render
// from fixtures.json, so the two services cannot drift.
package email

import (
	"embed"
	"encoding/json"
	"fmt"
	"strings"
)

//go:embed layout.html.mustache layout.txt.mustache brand.json
var files embed.FS

// Slots is what one email says; the layout owns everything else. Its JSON form is the slots of fixtures.json.
type Slots struct {
	// Title is the document title; the subject is the sender's.
	Title string `json:"title"`
	// Preheader is the line inboxes show beside the subject; it never carries a code.
	Preheader  string   `json:"preheader,omitempty"`
	Eyebrow    string   `json:"eyebrow,omitempty"`
	Headline   string   `json:"headline"`
	Paragraphs []string `json:"paragraphs,omitempty"`
	Code       *Code    `json:"code,omitempty"`
	Rows       []Row    `json:"rows,omitempty"`
	Button     *Button  `json:"button,omitempty"`
	Notes      []string `json:"notes,omitempty"`
	// Reason is the footer line saying why this address gets the email.
	Reason string `json:"reason,omitempty"`
	// Lang and Dir are the email's language and its direction (ltr or rtl); English and ltr when empty.
	Lang string `json:"lang,omitempty"`
	Dir  string `json:"dir,omitempty"`
	// Footer holds the footer's three labels in the email's language; English when nil.
	Footer *Footer `json:"footer,omitempty"`
}

// Footer is the footer's words: the Privacy and Terms link labels and the lead of the mailbox line.
type Footer struct {
	Privacy   string `json:"privacy"`
	Terms     string `json:"terms"`
	Questions string `json:"questions"`
}

// Code is a one-time code shown large in its own box, with a caption under it.
type Code struct {
	Value   string `json:"value"`
	Caption string `json:"caption"`
}

// Row is one label and value of the summary block.
type Row struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

// Button is the one action of the email; its Href is https, or http for a local run.
type Button struct {
	Label string `json:"label"`
	Href  string `json:"href"`
}

var (
	htmlTree, textTree []*node
	brand              map[string]any
)

func init() {
	for name, into := range map[string]*[]*node{"layout.html.mustache": &htmlTree, "layout.txt.mustache": &textTree} {
		src, err := files.ReadFile(name)
		if err != nil {
			panic(err)
		}
		if *into, err = parse(string(src)); err != nil {
			panic(fmt.Sprintf("%s: %v", name, err))
		}
	}
	raw, err := files.ReadFile("brand.json")
	if err != nil {
		panic(err)
	}
	if err := json.Unmarshal(raw, &brand); err != nil {
		panic(err)
	}
}

// Validate says why slots cannot be drawn, or returns nil.
func (s Slots) Validate() error {
	switch {
	case s.Title == "" || s.Headline == "":
		return fmt.Errorf("email: title and headline are required")
	case s.Code != nil && s.Code.Value == "":
		return fmt.Errorf("email: a code needs a value")
	case s.Button != nil && (s.Button.Label == "" || !(strings.HasPrefix(s.Button.Href, "https://") || strings.HasPrefix(s.Button.Href, "http://"))):
		return fmt.Errorf("email: a button needs a label and an http or https link")
	}
	return nil
}

// Render draws the slots as the HTML part and the plain-text part.
func Render(s Slots) (html, text string, err error) {
	if err := s.Validate(); err != nil {
		return "", "", err
	}
	raw, err := json.Marshal(s)
	if err != nil {
		return "", "", err
	}
	var data map[string]any
	if err := json.Unmarshal(raw, &data); err != nil {
		return "", "", err
	}
	root := map[string]any{"brand": brand, "light": brand["light"], "dark": brand["dark"]}
	for k, v := range data {
		root[k] = v
	}
	var h, t strings.Builder
	render(htmlTree, []frame{{value: root}}, true, &h)
	render(textTree, []frame{{value: root}}, false, &t)
	return h.String(), t.String(), nil
}
