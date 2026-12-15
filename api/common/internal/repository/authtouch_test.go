package repository

import (
	"go/ast"
	"go/parser"
	"go/token"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// What a session resolves to (session.go's principal and state) is cached for seconds. SQL that revokes a session or
// changes that state must sit in a function that calls TouchAuth, or the old session keeps working until its TTL.
var authWrite = regexp.MustCompile(`(?is)` +
	`UPDATE\s+account\s+\w*\s*SET\s+(?:(?:[^W]|W[^H])*?)\b(session_epoch|suspended_at|deletion_state|is_staff|age_band|parent_consent_state|messaging_restricted_until|live_suspended_until|review_account|username|email)\b` +
	`|UPDATE\s+account\s+\w*\s*SET\s*$` + // a set list built at run time
	`|INSERT\s+INTO\s+revoked_session` +
	`|(INSERT\s+INTO|DELETE\s+FROM)\s+account_role` +
	`|DELETE\s+FROM\s+account\b` +
	`|INSERT\s+INTO\s+designer_profile` +
	`|UPDATE\s+designer_profile\s+\w*\s*SET\s*$` +
	`|UPDATE\s+designer_profile\s+\w*\s*SET\s+(?:(?:[^W]|W[^H])*?)\bkyc_state\b`)

func TestAuthWritesTouchAuth(t *testing.T) {
	var checked int
	for _, dir := range []string{".", "../service", "../sweep", "../handler"} {
		files, _ := filepath.Glob(filepath.Join(dir, "*.go"))
		for _, file := range files {
			if strings.HasSuffix(file, "_test.go") {
				continue
			}
			f, err := parser.ParseFile(token.NewFileSet(), file, nil, 0)
			if err != nil {
				t.Fatal(err)
			}
			// Package-level SQL constants that write auth state, by name.
			consts := map[string]bool{}
			for _, d := range f.Decls {
				if g, ok := d.(*ast.GenDecl); ok {
					for _, spec := range g.Specs {
						if v, ok := spec.(*ast.ValueSpec); ok {
							for i, val := range v.Values {
								if lit, ok := val.(*ast.BasicLit); ok && lit.Kind == token.STRING && i < len(v.Names) {
									if s, _ := strconv.Unquote(lit.Value); authWrite.MatchString(s) {
										consts[v.Names[i].Name] = true
									}
								}
							}
						}
					}
				}
			}
			for _, d := range f.Decls {
				fn, ok := d.(*ast.FuncDecl)
				if !ok || fn.Body == nil {
					continue
				}
				writes, touches := false, false
				ast.Inspect(fn.Body, func(n ast.Node) bool {
					switch x := n.(type) {
					case *ast.BasicLit:
						if x.Kind == token.STRING {
							if s, _ := strconv.Unquote(x.Value); authWrite.MatchString(s) {
								writes = true
							}
						}
					case *ast.Ident:
						if consts[x.Name] {
							writes = true
						}
						if x.Name == "TouchAuth" || x.Name == "TouchAuthAll" {
							touches = true
						}
					}
					return true
				})
				if writes {
					checked++
					if !touches {
						t.Errorf("%s: %s writes session or account auth state but does not call TouchAuth: a cached session would outlive it (repository/authtouch.go)", file, fn.Name.Name)
					}
				}
			}
		}
	}
	if checked < 15 {
		t.Fatalf("only %d auth-writing functions found: the check is not looking", checked)
	}
}
