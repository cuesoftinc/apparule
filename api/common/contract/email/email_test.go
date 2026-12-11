package email

import (
	"bytes"
	"encoding/json"
	"flag"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

var update = flag.Bool("update", false, "rewrite golden/ from fixtures.json")

// repoRoot holds the files the layout takes its design from.
const repoRoot = "../../../.."

type fixture struct {
	ID    string `json:"id"`
	Slots Slots  `json:"slots"`
}

func loadFixtures(t *testing.T) []fixture {
	t.Helper()
	raw, err := os.ReadFile("fixtures.json")
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Fixtures []fixture `json:"fixtures"`
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&doc); err != nil {
		t.Fatal(err)
	}
	if len(doc.Fixtures) == 0 {
		t.Fatal("fixtures.json holds no fixture")
	}
	return doc.Fixtures
}

func readGolden(t *testing.T, id, ext string) string {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("golden", id+"."+ext))
	if err != nil {
		t.Fatalf("%v: run go test ./contract/email -update", err)
	}
	return string(raw)
}

func TestEveryFixtureRendersItsGolden(t *testing.T) {
	for _, f := range loadFixtures(t) {
		t.Run(f.ID, func(t *testing.T) {
			html, text, err := Render(f.Slots)
			if err != nil {
				t.Fatal(err)
			}
			if *update {
				for ext, body := range map[string]string{"html": html, "txt": text} {
					if err := os.WriteFile(filepath.Join("golden", f.ID+"."+ext), []byte(body), 0o644); err != nil {
						t.Fatal(err)
					}
				}
				return
			}
			if got := readGolden(t, f.ID, "html"); got != html {
				t.Errorf("html differs from golden/%s.html at byte %d", f.ID, firstDifference(html, got))
			}
			if got := readGolden(t, f.ID, "txt"); got != text {
				t.Errorf("text differs from golden/%s.txt at byte %d", f.ID, firstDifference(text, got))
			}
		})
	}
}

func firstDifference(a, b string) int {
	i := 0
	for i < len(a) && i < len(b) && a[i] == b[i] {
		i++
	}
	return i
}

var hexColour = regexp.MustCompile(`#[0-9A-Fa-f]{6}\b`)

func brandColours(t *testing.T, mode string) map[string]string {
	t.Helper()
	out := map[string]string{}
	for k, v := range brand[mode].(map[string]any) {
		out[k] = v.(string)
	}
	return out
}

func escapeText(s string) string { return htmlEscaper.Replace(s) }

func TestRenderRefusesWhatTheLayoutCannotDraw(t *testing.T) {
	ok := Slots{Title: "T", Headline: "H"}
	for name, s := range map[string]Slots{
		"no title":            {Headline: "H"},
		"no headline":         {Title: "T"},
		"empty code":          {Title: "T", Headline: "H", Code: &Code{}},
		"script link":         {Title: "T", Headline: "H", Button: &Button{Label: "Go", Href: "javascript:alert(1)"}},
		"button with no link": {Title: "T", Headline: "H", Button: &Button{Label: "Go"}},
		"link with no label":  {Title: "T", Headline: "H", Button: &Button{Href: "https://apparule.com"}},
	} {
		if _, _, err := Render(s); err == nil {
			t.Errorf("%s rendered", name)
		}
	}
	if _, _, err := Render(ok); err != nil {
		t.Fatal(err)
	}
}

func TestValuesAreEscapedInTheHTMLAndNotInTheText(t *testing.T) {
	html, text, err := Render(Slots{Title: `A "t" & <b>`, Headline: `<img src=x onerror=1>`, Paragraphs: []string{`it's <i>`}, Button: &Button{Label: "Go", Href: "https://apparule.com/?a=1&b=2"}})
	if err != nil {
		t.Fatal(err)
	}
	for _, bad := range []string{"<img src=x", "<i>", `<b>`} {
		if strings.Contains(html, bad) {
			t.Errorf("html carries %q unescaped", bad)
		}
	}
	for _, want := range []string{`&lt;img src=x onerror=1&gt;`, `it&#39;s &lt;i&gt;`, `?a=1&amp;b=2`, `A &quot;t&quot; &amp; &lt;b&gt;`} {
		if !strings.Contains(html, want) {
			t.Errorf("html lacks %q", want)
		}
	}
	if !strings.Contains(text, `<img src=x onerror=1>`) || !strings.Contains(text, "?a=1&b=2") {
		t.Errorf("text escaped: %q", text)
	}
}

func TestMustacheSubset(t *testing.T) {
	cases := []struct{ name, tpl, want string }{
		{"escaped and raw", `{{a}}|{{{a}}}`, `&lt;|<`},
		{"missing is empty", `[{{nope}}][{{a.b.c}}]`, `[][]`},
		{"dotted path", `{{o.k}}`, `v`},
		{"list with flags", `{{#l}}{{^_first}},{{/_first}}{{.}}{{#_last}}.{{/_last}}{{/l}}`, `x,y,z.`},
		{"empty list is false", `{{#e}}no{{/e}}{{^e}}yes{{/e}}`, `yes`},
		{"string section pushes the string", `{{#s}}<{{.}}>{{/s}}`, `<str>`},
		{"outer names reach into a section", `{{#o}}{{k}}{{a}}{{/o}}`, `v&lt;`},
		{"inverted on empty string", `{{^blank}}empty{{/blank}}`, `empty`},
		{"quotes", `{{q}}`, `&quot;&#39;&amp;`},
	}
	data := map[string]any{"a": "<", "o": map[string]any{"k": "v"}, "l": []any{"x", "y", "z"}, "e": []any{}, "s": "str", "blank": "", "q": `"'&`}
	for _, c := range cases {
		nodes, err := parse(c.tpl)
		if err != nil {
			t.Fatal(c.name, err)
		}
		var b strings.Builder
		render(nodes, []frame{{value: data}}, true, &b)
		if b.String() != c.want {
			t.Errorf("%s: %q, want %q", c.name, b.String(), c.want)
		}
	}
	for _, bad := range []string{`{{#a}}`, `{{/a}}`, `{{#a}}{{/b}}`} {
		if _, err := parse(bad); err == nil {
			t.Errorf("%q parsed", bad)
		}
	}
}
