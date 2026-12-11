package email

import (
	"bytes"
	"encoding/json"
	"flag"
	"image/png"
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

func TestGoldenFolderHoldsOnlyFixtures(t *testing.T) {
	want := map[string]bool{}
	for _, f := range loadFixtures(t) {
		want[f.ID+".html"], want[f.ID+".txt"] = true, true
	}
	entries, err := os.ReadDir("golden")
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != len(want) {
		t.Errorf("golden/ holds %d files, fixtures.json names %d", len(entries), len(want))
	}
	for _, e := range entries {
		if !want[e.Name()] {
			t.Errorf("golden/%s belongs to no fixture", e.Name())
		}
	}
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

func TestRenderedColoursAreTheBrandTokens(t *testing.T) {
	allowed := map[string]bool{}
	for _, mode := range []string{"light", "dark"} {
		for _, c := range brandColours(t, mode) {
			allowed[strings.ToUpper(c)] = true
		}
	}
	for _, f := range loadFixtures(t) {
		html, _, err := Render(f.Slots)
		if err != nil {
			t.Fatal(err)
		}
		used := hexColour.FindAllString(html, -1)
		if len(used) < 20 {
			t.Fatalf("%s: only %d colours rendered, so nothing was checked", f.ID, len(used))
		}
		for _, c := range used {
			if !allowed[strings.ToUpper(c)] {
				t.Errorf("%s: colour %s is not in brand.json", f.ID, c)
			}
		}
	}
}

// brand.json is a copy of the design tokens; the mobile tokens file and the web stylesheet are the sources it must equal.
func TestBrandColoursEqualTheDesignTokens(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join(repoRoot, "mobile/flutter/design/tokens/apparule.tokens.json"))
	if err != nil {
		t.Fatal(err)
	}
	var tokens struct {
		Color map[string]map[string]string `json:"color"`
	}
	if err := json.Unmarshal(raw, &tokens); err != nil {
		t.Fatal(err)
	}
	mobile := map[string]string{"ground": "bg-ground", "surface": "bg-surface", "hairline": "line-hairline", "text": "text-primary", "muted": "text-secondary",
		"accent": "accent-default", "onAccent": "text-on-accent", "link": "accent-pressed", "tint": "accent-tint"}
	web := map[string]string{"ground": "--ap-bg-ground", "surface": "--ap-bg", "hairline": "--ap-border", "text": "--ap-text", "muted": "--ap-text-2",
		"accent": "--ap-accent-start", "onAccent": "--ap-on-accent", "link": "--ap-link", "tint": "--ap-accent-tint"}
	css, err := os.ReadFile(filepath.Join(repoRoot, "web/src/design/tokens.css"))
	if err != nil {
		t.Fatal(err)
	}
	light, rest, _ := strings.Cut(string(css), `[data-theme="dark"] {`)
	blocks := map[string]string{"light": light, "dark": strings.SplitN(rest, "}", 2)[0]}
	for _, mode := range []string{"light", "dark"} {
		for name, got := range brandColours(t, mode) {
			if want := tokens.Color[mobile[name]][mode]; !strings.EqualFold(got, want) {
				t.Errorf("%s %s = %s, the mobile token %s is %s", mode, name, got, mobile[name], want)
			}
			m := regexp.MustCompile(regexp.QuoteMeta(web[name]) + `:\s*(#[0-9a-fA-F]{6})`).FindStringSubmatch(blocks[mode])
			if m == nil || !strings.EqualFold(m[1], got) {
				t.Errorf("%s %s = %s, the web token %s is %v", mode, name, got, web[name], m)
			}
		}
	}
}

func TestHostedHeaderImagesAreInTheWebPublicFolder(t *testing.T) {
	header := brand["header"].(map[string]any)
	for _, mode := range []string{"light", "dark"} {
		url := header[mode].(string)
		path, ok := strings.CutPrefix(url, "https://apparule.com/")
		if !ok {
			t.Fatalf("%s header %q is not on apparule.com", mode, url)
		}
		f, err := os.Open(filepath.Join(repoRoot, "web/public", path))
		if err != nil {
			t.Fatal(err)
		}
		cfg, err := png.DecodeConfig(f)
		f.Close()
		if err != nil {
			t.Fatalf("%s: %v", path, err)
		}
		if cfg.Width != 1200 || cfg.Height != 198 {
			t.Errorf("%s is %dx%d, the band is drawn at 2x of %sx%s", path, cfg.Width, cfg.Height, header["width"], header["height"])
		}
	}
}

// The footer carries the legal pages and the support mailbox the web app gives.
func TestFooterIdentityMatchesTheWebApp(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join(repoRoot, "web/src/lib/support.ts"))
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{"PRIVACY_NOTICE_URL": brand["privacy"].(string), "TERMS_URL": brand["terms"].(string), "SUPPORT_EMAIL": brand["mailbox"].(string)} {
		if !strings.Contains(string(raw), name+` = "`+want+`"`) {
			t.Errorf("web/src/lib/support.ts does not give %s = %q", name, want)
		}
	}
}

func TestEveryEmailIsDesigned(t *testing.T) {
	for _, f := range loadFixtures(t) {
		t.Run(f.ID, func(t *testing.T) {
			html, text, err := Render(f.Slots)
			if err != nil {
				t.Fatal(err)
			}
			for _, want := range []string{
				`<title>` + escapeText(f.Slots.Title) + `</title>`,
				`prefers-color-scheme:dark`, `[data-ogsc]`, `[data-ogsb]`, `name="color-scheme" content="light dark"`,
				brand["header"].(map[string]any)["light"].(string), brand["header"].(map[string]any)["dark"].(string),
				`role="presentation"`, `Privacy</a>`, `Terms</a>`, `mailto:hello@cuesoft.io`, `APPARULE BY CUESOFT`,
				`Cuesoft Inc., 8 The Green, Suite 300, Dover, DE 19901, United States`,
				`Cuesoft Nigeria Limited, 39 Alfred Rewane Road, 3rd Floor Mulliner Towers, Ikoyi, Lagos, Nigeria`,
				`display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all;">` + escapeText(f.Slots.Preheader),
			} {
				if !strings.Contains(html, want) {
					t.Errorf("html lacks %q", want)
				}
			}
			for _, want := range []string{f.Slots.Headline, "Privacy: https://privacy.cuesoft.io/apparule/", "Terms: https://terms.cuesoft.io/apparule/", "hello@cuesoft.io", "APPARULE BY CUESOFT"} {
				if !strings.Contains(text, want) {
					t.Errorf("text lacks %q", want)
				}
			}
			if b := f.Slots.Button; b != nil && (!strings.Contains(html, `href="`+b.Href+`"`) || !strings.Contains(text, b.Label+": "+b.Href)) {
				t.Errorf("the button %v is not in both parts", b)
			}
			if c := f.Slots.Code; c != nil {
				if !strings.Contains(html, ">"+c.Value+"<") || !strings.Contains(text, "Code: "+c.Value) || !strings.Contains(html, c.Caption) {
					t.Errorf("the code %v is not in both parts", c)
				}
				for _, where := range []string{f.Slots.Title, f.Slots.Preheader, f.Slots.Headline} {
					if strings.Contains(where, c.Value) {
						t.Errorf("the code is in %q", where)
					}
				}
			}
			if strings.Contains(html, "<script") || regexp.MustCompile(`<[a-z]+[ >]`).MatchString(text) {
				t.Error("a script in the html or markup in the text")
			}
		})
	}
}

func escapeText(s string) string { return htmlEscaper.Replace(s) }

func TestBrandLineNamesNoCountryOrCurrency(t *testing.T) {
	line := strings.ToLower(brand["line"].(string))
	for _, word := range []string{"nigeria", "nigerian", "naira", "ngn", "africa", "uk", "usa", "dollar", "pound"} {
		if regexp.MustCompile(`\b` + word + `\b`).MatchString(line) {
			t.Errorf("the brand line %q names %q", line, word)
		}
	}
}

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
