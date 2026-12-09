package router

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// A comment that names pkg.Name of a package in internal/ names something
// that exists there, so a renamed or wrong name (parentHeld for parentOpen)
// fails the build. Snake case names are topics, not identifiers.
func TestCommentsNameRealIdentifiers(t *testing.T) {
	root := ".."
	entries, err := os.ReadDir(root)
	if err != nil {
		t.Fatal(err)
	}
	decls := map[string]map[string]bool{}
	for _, e := range entries {
		if e.IsDir() {
			decls[e.Name()] = packageNames(t, filepath.Join(root, e.Name()))
		}
	}
	var pkgs []string
	for name := range decls {
		pkgs = append(pkgs, regexp.QuoteMeta(name))
	}
	ref := regexp.MustCompile(`\b(` + strings.Join(pkgs, "|") + `)\.([A-Za-z_][A-Za-z0-9_]*)\b`)
	files := map[string]bool{"md": true, "go": true, "sql": true, "yaml": true, "json": true, "ts": true, "tsx": true, "dart": true}
	checked := 0
	err = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") {
			return err
		}
		f, err := parser.ParseFile(token.NewFileSet(), path, nil, parser.ParseComments)
		if err != nil {
			return err
		}
		for _, group := range f.Comments {
			for _, m := range ref.FindAllStringSubmatch(group.Text(), -1) {
				if files[m[2]] || strings.Contains(m[2], "_") {
					continue
				}
				checked++
				if !decls[m[1]][m[2]] {
					t.Errorf("%s: the comment names %s.%s, which does not exist", path, m[1], m[2])
				}
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if checked < 5 {
		t.Fatalf("read %d references; the scan read nothing", checked)
	}
}

// packageNames are the top-level names declared in dir, tests included.
func packageNames(t *testing.T, dir string) map[string]bool {
	t.Helper()
	out := map[string]bool{}
	matches, _ := filepath.Glob(filepath.Join(dir, "*.go"))
	for _, path := range matches {
		f, err := parser.ParseFile(token.NewFileSet(), path, nil, parser.SkipObjectResolution)
		if err != nil {
			t.Fatal(err)
		}
		for _, d := range f.Decls {
			switch d := d.(type) {
			case *ast.FuncDecl:
				out[d.Name.Name] = true
			case *ast.GenDecl:
				for _, s := range d.Specs {
					switch s := s.(type) {
					case *ast.TypeSpec:
						out[s.Name.Name] = true
					case *ast.ValueSpec:
						for _, n := range s.Names {
							out[n.Name] = true
						}
					}
				}
			}
		}
	}
	return out
}
