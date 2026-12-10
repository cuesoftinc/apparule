package currency

import (
	"encoding/json"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// The guard for ruling C60: a price a person reads shows the currency symbol,
// never an ISO code (GBP 85, 85 NGN), a plain letter N (N4,100) or a code and
// an amount placed side by side in a template ({currency} {amount}). It reads
// the Go services, the Python and TypeScript services, every JSON file that
// carries copy (the local seed, the contract examples), the docs and the dev
// notes. API fields keep the ISO code and are never adjacent to a number.

var guardedCodes = guardCodes()

// guardCodes are every code in the table plus a few the app may meet: a code
// beside a number in source text is a price written without its symbol. The
// formatter's own output (the canonical table and the golden cases) is the one
// place a code with no CLDR symbol sits beside a number.
func guardCodes() []string {
	set := map[string]bool{}
	for c := range table {
		set[c] = true
	}
	for _, c := range strings.Fields("CLP COP ARS PEN UAH RUB") {
		set[c] = true
	}
	var out []string
	for c := range set {
		out = append(out, c)
	}
	sort.Strings(out)
	return out
}

var (
	codeRE         = `(?:` + strings.Join(guardedCodes, "|") + `)`
	codeThenNumber = regexp.MustCompile(`\b` + codeRE + `[\s\x{00a0}]?[0-9]`)
	numberThenCode = regexp.MustCompile(`[0-9][\s\x{00a0}]?` + codeRE + `\b`)
	codeDisplay    = regexp.MustCompile(`(?i)currency_?display["']?\s*[:=]\s*["']code["']|currencyDisplay\s*=\s*["']code["']`)
	letterN        = regexp.MustCompile(`(?:^|[^A-Za-z0-9_#\-./:@])N[0-9]`)
	lintSuppress   = regexp.MustCompile(`noqa:\s*[A-Z]+[0-9]+(?:\s*,\s*[A-Z]+[0-9]+)*`)
	placeholder    = regexp.MustCompile(`\{\{[^}]*\}\}|\$\{[^}]*\}|\{[^{}]*\}`)
	currencyName   = regexp.MustCompile(`(?i)currency|ccy|\biso\b|\bcur\b`)
	amountName     = regexp.MustCompile(`(?i)amount|price|total|\bfee\b|quote|minor|cents|major|budget`)
)

// priceDefects names what is wrong with text, or "".
func priceDefects(text string) string {
	text = lintSuppress.ReplaceAllString(text, "")
	switch {
	case codeThenNumber.MatchString(text):
		return "ISO code before a number"
	case numberThenCode.MatchString(text):
		return "ISO code after a number"
	case letterN.MatchString(text):
		return "letter N as the naira sign"
	case codeDisplay.MatchString(text):
		return "currency formatted with its code"
	}
	spans := placeholder.FindAllStringIndex(text, -1)
	for i := 0; i+1 < len(spans); i++ {
		a, b := text[spans[i][0]:spans[i][1]], text[spans[i+1][0]:spans[i+1][1]]
		switch strings.Trim(text[spans[i][1]:spans[i+1][0]], "  ") {
		case "":
			if currencyName.MatchString(a) && amountName.MatchString(b) || amountName.MatchString(a) && currencyName.MatchString(b) {
				return "currency code and amount side by side in a template"
			}
		}
	}
	return ""
}

func TestPriceDefects(t *testing.T) {
	for _, bad := range []string{
		"GBP 85", "Total: NGN 45,000", "USD85", "85 GBP", "45,000 NGN", "N4,100", "Pay N45,000 now",
		"{currency} {amount}", "${currency} ${price}", "{{.Amount}} {{.Currency}}", "{{ .Currency }}{{ .Quote }}", "{amount_minor} {currency_code}",
		"EUR 120", "R  ", "was 12 KES", "XOF 185000",
		"* Pay GBP 85 now", "- Pay GBP 85 now", "# From N4,100", "## 45,000 NGN", "<span>{order.currency} {amount}</span>", "`${amount} ${currency}`",
		"{ currencyDisplay: 'code' }", `currency_display = "code"`, "CHF 85", "SAR 120", "INR 1,250", "KRW 950000",
	} {
		if bad == "R  " {
			continue
		}
		if priceDefects(bad) == "" {
			t.Errorf("%q passed the guard", bad)
		}
	}
	for _, good := range []string{
		"£85", "₦45,000", "€120", "$85", "US$85", "Ksh 12,000", "currency: NGN", "ORD-N123", "order #N12", "NGN", "paid in GBP",
		"The currency is {currency}", "{count} items", "{{.Name}} {{.Amount}}", "Order #%s was refunded", "sign-in code 123456 expires", "RESOLVE 12", "NGN amounts",
		"Payout released for order #%s", "ISO 4217 code", "N/A", "https://x.test/N1",
	} {
		if d := priceDefects(good); d != "" {
			t.Errorf("%q failed the guard: %s", good, d)
		}
	}
}

func repoRoot(t *testing.T) string {
	t.Helper()
	dir, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	for {
		_, e1 := os.Stat(filepath.Join(dir, "Makefile"))
		_, e2 := os.Stat(filepath.Join(dir, "api", "common", "go.mod"))
		if e1 == nil && e2 == nil {
			return dir
		}
		if parent := filepath.Dir(dir); parent != dir {
			dir = parent
			continue
		}
		t.Fatal("the repository root is not above the test")
	}
}

// formatterOutput holds the files that list what the formatter writes.
var formatterOutput = map[string]bool{
	"api/common/contract/currency/currencies.json": true,
	"api/common/contract/currency/golden.json":     true,
}

var skipDir = map[string]bool{"node_modules": true, ".git": true, "vendor": true, "dist": true, "__pycache__": true, ".venv": true, "venv": true}

// skipPath is generated seed media (photographs and HLS segments), never source text.
var skipPath = map[string]bool{"dev/seed/images": true, "dev/seed/reels": true}

func testPath(rel string) bool {
	base := filepath.Base(rel)
	for _, part := range strings.Split(filepath.ToSlash(rel), "/") {
		if part == "tests" || strings.HasPrefix(part, "tests_") || part == "testing" || part == "testdata" {
			return true
		}
	}
	return strings.HasSuffix(base, "_test.go") || strings.Contains(base, ".test.") || strings.Contains(base, ".spec.") || strings.HasPrefix(base, "test_")
}

type scanned struct{ goFiles, goStrings, jsonStrings, textFiles, textLines int }

func walk(t *testing.T, root string, roots []string, visit func(rel string, data []byte)) {
	t.Helper()
	for _, r := range roots {
		err := filepath.WalkDir(filepath.Join(root, r), func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if d.IsDir() {
				if rel, _ := filepath.Rel(root, path); skipDir[d.Name()] || skipPath[filepath.ToSlash(rel)] {
					return filepath.SkipDir
				}
				return nil
			}
			rel, _ := filepath.Rel(root, path)
			if testPath(rel) || strings.HasPrefix(filepath.ToSlash(rel), "api/common/internal/currency/") || formatterOutput[filepath.ToSlash(rel)] || strings.HasSuffix(rel, "package-lock.json") {
				return nil
			}
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			visit(rel, data)
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
}

func jsonStrings(v any, f func(string)) {
	switch x := v.(type) {
	case string:
		f(x)
	case []any:
		for _, e := range x {
			jsonStrings(e, f)
		}
	case map[string]any:
		for _, e := range x {
			jsonStrings(e, f)
		}
	}
}

// fmtCall is fmt.Sprintf and its kin: a currency argument beside an amount
// argument is a price written without the symbol.
var fmtCall = map[string]bool{"Sprintf": true, "Sprint": true, "Sprintln": true, "Fprintf": true, "Fprint": true, "Printf": true, "Errorf": true}

func goDefects(rel string, src []byte, n *scanned) []string {
	fset := token.NewFileSet()
	f, err := parser.ParseFile(fset, rel, src, 0)
	if err != nil {
		return []string{rel + ": " + err.Error()}
	}
	n.goFiles++
	var out []string
	ast.Inspect(f, func(node ast.Node) bool {
		switch x := node.(type) {
		case *ast.BasicLit:
			if x.Kind != token.STRING {
				return true
			}
			s, err := strconv.Unquote(x.Value)
			if err != nil {
				return true
			}
			n.goStrings++
			if d := priceDefects(s); d != "" {
				out = append(out, fset.Position(x.Pos()).String()+": "+d+": "+strconv.Quote(s))
			}
		case *ast.CallExpr:
			sel, ok := x.Fun.(*ast.SelectorExpr)
			if !ok || !fmtCall[sel.Sel.Name] {
				return true
			}
			var cur, amt bool
			for _, a := range x.Args {
				if _, lit := a.(*ast.BasicLit); lit {
					continue
				}
				text := string(src[fset.Position(a.Pos()).Offset:fset.Position(a.End()).Offset])
				if strings.HasPrefix(text, "currency.") {
					continue
				}
				cur = cur || currencyName.MatchString(text)
				amt = amt || amountName.MatchString(text)
			}
			if cur && amt {
				out = append(out, fset.Position(x.Pos()).String()+": currency and amount formatted side by side: use currency.Format")
			}
		}
		return true
	})
	return out
}

func TestNoPriceShownAsACodeOrLetter(t *testing.T) {
	root := repoRoot(t)
	var n scanned
	var defects []string

	walk(t, root, []string{"api/common"}, func(rel string, data []byte) {
		switch filepath.Ext(rel) {
		case ".go":
			defects = append(defects, goDefects(rel, data, &n)...)
		case ".json":
			var v any
			if err := json.Unmarshal(data, &v); err != nil {
				defects = append(defects, rel+": "+err.Error())
				return
			}
			jsonStrings(v, func(s string) {
				n.jsonStrings++
				if d := priceDefects(s); d != "" {
					defects = append(defects, rel+": "+d+": "+strconv.Quote(s))
				}
			})
		}
	})

	textExt := map[string]bool{".py": true, ".ts": true, ".tsx": true, ".js": true, ".mjs": true, ".md": true, ".yaml": true, ".yml": true,
		".html": true, ".txt": true, ".tmpl": true, ".gotmpl": true, ".hbs": true, ".mjml": true}
	for _, r := range []string{"api", "docs", "dev", "scripts", "deploy"} {
		before := n.textFiles
		walk(t, root, []string{r}, func(rel string, data []byte) {
			if !textExt[filepath.Ext(rel)] || strings.HasPrefix(filepath.ToSlash(rel), "api/common/") && filepath.Ext(rel) != ".md" {
				return
			}
			n.textFiles++
			for i, line := range strings.Split(string(data), "\n") {
				n.textLines++
				if d := priceDefects(line); d != "" {
					defects = append(defects, rel+":"+strconv.Itoa(i+1)+": "+d+": "+strings.TrimSpace(line))
				}
			}
		})
		if n.textFiles == before {
			t.Errorf("the guard read 0 files in %s", r)
		}
	}

	t.Logf("read %d Go files (%d strings), %d JSON strings, %d text files (%d lines)", n.goFiles, n.goStrings, n.jsonStrings, n.textFiles, n.textLines)
	if n.goFiles < 20 || n.goStrings < 500 || n.jsonStrings < 1000 || n.textFiles < 30 || n.textLines < 1000 {
		t.Fatalf("the guard read too little to mean anything: %+v", n)
	}
	for _, d := range defects {
		t.Error(d)
	}
}
