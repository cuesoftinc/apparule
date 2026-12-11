package service

import (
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

// repoRoot is the repository root, from this package's directory.
const repoRoot = "../../../../"

// documented reads every "`<status> <code>`" the docs name as an error.
var documentedError = regexp.MustCompile("`([2345][0-9][0-9]) ([a-z][a-z_]+)`")

// statusNames maps net/http status constants to their numbers.
var statusNames = map[string]int{
	"StatusBadRequest": 400, "StatusUnauthorized": 401, "StatusForbidden": 403, "StatusNotFound": 404,
	"StatusConflict": 409, "StatusGone": 410, "StatusRequestEntityTooLarge": 413, "StatusUnsupportedMediaType": 415,
	"StatusUnprocessableEntity": 422, "StatusTooManyRequests": 429, "StatusInternalServerError": 500,
	"StatusBadGateway": 502, "StatusServiceUnavailable": 503,
}

// statusOfCall is the status a response helper carries in its name.
var statusOfCall = map[string]int{
	"conflict": 409, "forbidden": 403, "forbiddenReason": 403, "adForbidden": 403, "adInvalid": 422,
	"adNotEditable": 409, "rateLimited": 429, "notFound": 404, "requireRole": 403,
}

type pair struct {
	status int
	code   string
}

// producedByCommon is every (status, code) api/common's Go source can answer,
// read from the calls and literals that build an error.
func producedByCommon(t *testing.T) map[pair]bool {
	t.Helper()
	out := map[pair]bool{}
	codeShape := regexp.MustCompile(`^[a-z][a-z_]+$`)
	root := filepath.Join(repoRoot, "api", "common")
	fset := token.NewFileSet()
	files := 0
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		f, err := parser.ParseFile(fset, path, nil, 0)
		if err != nil {
			return err
		}
		files++
		ast.Inspect(f, func(n ast.Node) bool {
			var status int
			var codes []string
			add := func(e ast.Expr) {
				switch v := e.(type) {
				case *ast.BasicLit:
					if v.Kind == token.INT {
						if n, err := strconv.Atoi(v.Value); err == nil && n >= 400 && n < 600 {
							status = n
						}
					} else if s, err := strconv.Unquote(v.Value); err == nil && v.Kind == token.STRING && codeShape.MatchString(s) {
						codes = append(codes, s)
					}
				case *ast.SelectorExpr:
					if x, ok := v.X.(*ast.Ident); ok && x.Name == "http" && statusNames[v.Sel.Name] != 0 {
						status = statusNames[v.Sel.Name]
					}
				}
			}
			switch v := n.(type) {
			case *ast.CallExpr:
				name := ""
				switch fn := v.Fun.(type) {
				case *ast.Ident:
					name = fn.Name
				case *ast.SelectorExpr:
					name = fn.Sel.Name
				}
				if s, ok := statusOfCall[name]; ok {
					status = s
				}
				if name == "invalid" {
					out[pair{422, "validation_failed"}] = true
				}
				for _, a := range v.Args {
					add(a)
				}
			case *ast.CompositeLit:
				for _, el := range v.Elts {
					if kv, ok := el.(*ast.KeyValueExpr); ok {
						if k, ok := kv.Key.(*ast.Ident); ok && (k.Name == "Status" || k.Name == "Code") {
							add(kv.Value)
						}
					}
				}
			}
			if status != 0 {
				for _, c := range codes {
					out[pair{status, c}] = true
				}
			}
			return true
		})
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if files < 50 || len(out) < 50 {
		t.Fatalf("read %d files and %d error pairs from api/common", files, len(out))
	}
	return out
}

// sourceOutsideCommon is the non-test source of the other services and the
// shared contract, where a few documented codes are produced.
func sourceOutsideCommon(t *testing.T) map[string]string {
	t.Helper()
	out := map[string]string{}
	api := filepath.Join(repoRoot, "api")
	skip := map[string]bool{"node_modules": true, "__pycache__": true, ".venv": true, "dist": true, "tests": true, "test": true}
	err := filepath.WalkDir(api, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			if skip[d.Name()] || path == filepath.Join(api, "common") {
				return filepath.SkipDir
			}
			return nil
		}
		base := d.Name()
		switch {
		case strings.HasSuffix(base, "_test.go"), strings.HasSuffix(base, ".spec.ts"), strings.HasSuffix(base, ".test.ts"), strings.HasPrefix(base, "test_"):
			return nil
		case strings.HasSuffix(base, ".go"), strings.HasSuffix(base, ".py"), strings.HasSuffix(base, ".ts"):
			raw, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			out[path] = string(raw)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// testSource is every test file under api/ that can name a code.
func testSource(t *testing.T) string {
	t.Helper()
	var b strings.Builder
	files := 0
	skip := map[string]bool{"node_modules": true, "__pycache__": true, ".venv": true, "dist": true}
	err := filepath.WalkDir(filepath.Join(repoRoot, "api"), func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			if skip[d.Name()] {
				return filepath.SkipDir
			}
			return nil
		}
		base := d.Name()
		if base == "error_catalog_test.go" {
			return nil
		}
		if strings.HasSuffix(base, "_test.go") || strings.HasSuffix(base, ".spec.ts") || strings.HasSuffix(base, ".test.ts") ||
			(strings.HasPrefix(base, "test_") && strings.HasSuffix(base, ".py")) {
			raw, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			files++
			b.Write(raw)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if files < 50 {
		t.Fatalf("read %d test files", files)
	}
	return b.String()
}

// documentedErrors is every (status, code) the flows, the API reference and
// the engineering page name, with the files that name it.
func documentedErrors(t *testing.T) map[pair][]string {
	t.Helper()
	paths, err := filepath.Glob(filepath.Join(repoRoot, "docs", "flows", "*.md"))
	if err != nil || len(paths) == 0 {
		t.Fatalf("read no flows: %v", err)
	}
	for _, p := range []string{"engineering.md", "api.md", "capture-qc.md"} {
		paths = append(paths, filepath.Join(repoRoot, "docs", p))
	}
	out := map[pair][]string{}
	for _, p := range paths {
		raw, err := os.ReadFile(p)
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range documentedError.FindAllStringSubmatch(string(raw), -1) {
			status, _ := strconv.Atoi(m[1])
			k := pair{status, m[2]}
			out[k] = append(out[k], filepath.Base(p))
		}
	}
	if len(out) < 100 {
		t.Fatalf("read only %d documented errors", len(out))
	}
	return out
}

// computed names the documented errors whose status is set from a variable or
// a constant, where the call alone does not show it: the file, and the text in
// it that must stay, so the claim stays checked.
var computed = map[pair]struct {
	file    string
	needles []string
}{
	{409, "account_conflict"}:        {"api/common/internal/handler/auth_apple_native.go", []string{"ErrAppleAccountConflict", "http.StatusConflict", "signInFailure"}},
	{403, "human_proof_required"}:    {"api/common/internal/proof/proof.go", []string{`"human_proof_required"`, "403 human_proof_required"}},
	{503, "human_proof_unavailable"}: {"api/common/internal/proof/proof.go", []string{`"human_proof_unavailable"`, "with 503"}},
}

// knownUntested are documented codes with a producer and no test naming them
// yet. A code leaves the list when a test names it (the stale entry fails); a
// new documented code with no test fails at once.
var knownUntested = map[string]bool{
	"accreditation_not_requested": true,
	"appeal_closed":               true,
	"body_unavailable":            true,
	"inquiry_closed":              true,
	"payout_country_unavailable":  true,
	"snapshot_invalid":            true,
	"too_many_inquiries":          true,
	"verification_not_open":       true,
}

// TestEveryDocumentedErrorCodeIsProducedWithItsStatus: a code the docs promise
// is one the source answers, with the status the docs give.
func TestEveryDocumentedErrorCodeIsProducedWithItsStatus(t *testing.T) {
	produced := producedByCommon(t)
	others := sourceOutsideCommon(t)
	var missing []string
	for k, files := range documentedErrors(t) {
		if produced[k] {
			continue
		}
		if c, ok := computed[k]; ok {
			raw, err := os.ReadFile(filepath.Join(repoRoot, c.file))
			if err != nil {
				t.Fatal(err)
			}
			ok := true
			for _, n := range c.needles {
				ok = ok && strings.Contains(string(raw), n)
			}
			if ok {
				continue
			}
		}
		found := false
		for path, src := range others {
			if strings.Contains(src, `"`+k.code+`"`) || strings.Contains(src, `'`+k.code+`'`) {
				found = true
				_ = path
				break
			}
		}
		if !found {
			missing = append(missing, strconv.Itoa(k.status)+" "+k.code+" ("+strings.Join(dedupe(files), ", ")+")")
		}
	}
	sort.Strings(missing)
	if len(missing) > 0 {
		t.Errorf("%d documented errors no source answers with that status:\n%s", len(missing), strings.Join(missing, "\n"))
	}
}

// TestEveryDocumentedErrorCodeHasATest: each code appears in a test that
// asserts it.
func TestEveryDocumentedErrorCodeHasATest(t *testing.T) {
	tests := testSource(t)
	seen := map[string]bool{}
	var missing, stale []string
	for k, files := range documentedErrors(t) {
		if seen[k.code] {
			continue
		}
		seen[k.code] = true
		named := strings.Contains(tests, `"`+k.code+`"`) || strings.Contains(tests, `'`+k.code+`'`) || strings.Contains(tests, "`"+k.code+"`")
		switch {
		case !named && !knownUntested[k.code]:
			missing = append(missing, k.code+" ("+strings.Join(dedupe(files), ", ")+")")
		case named && knownUntested[k.code]:
			stale = append(stale, k.code)
		}
	}
	for code := range knownUntested {
		if !seen[code] {
			stale = append(stale, code)
		}
	}
	sort.Strings(missing)
	sort.Strings(stale)
	if len(missing) > 0 {
		t.Errorf("%d documented codes no test names:\n%s", len(missing), strings.Join(missing, "\n"))
	}
	if len(stale) > 0 {
		t.Errorf("remove from knownUntested (a test names it now, or the docs no longer do): %s", strings.Join(stale, ", "))
	}
	t.Logf("%d documented codes, %d without a test yet", len(seen), len(knownUntested))
}

func dedupe(in []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, s := range in {
		if !seen[s] {
			seen[s] = true
			out = append(out, s)
		}
	}
	sort.Strings(out)
	return out
}
