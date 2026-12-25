package service

import (
	"encoding/json"
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// refKindHelpers are the note builders that take the reference kind as an
// argument, with that argument's position.
var refKindHelpers = map[string]int{"note0": 3, "note2": 3}

// TestEveryNotificationRefKindIsInTheContract fails the build when the service
// sends a notification whose ref.kind the notifications.created contract does
// not list: the outbox parks such a row and nobody is ever told (ENG-234).
// Every kind must be a string literal here, so the check sees them all.
func TestEveryNotificationRefKindIsInTheContract(t *testing.T) {
	allowed := contractRefKinds(t)
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	fset := token.NewFileSet()
	sent := map[string][]string{}
	add := func(kind string, pos token.Pos) {
		sent[kind] = append(sent[kind], fset.Position(pos).String())
	}
	for _, name := range files {
		if strings.HasSuffix(name, "_test.go") {
			continue
		}
		file, err := parser.ParseFile(fset, name, nil, 0)
		if err != nil {
			t.Fatal(err)
		}
		ast.Inspect(file, func(n ast.Node) bool {
			switch n := n.(type) {
			case *ast.CompositeLit:
				for _, el := range n.Elts {
					kv, ok := el.(*ast.KeyValueExpr)
					if !ok {
						continue
					}
					if key, ok := kv.Key.(*ast.Ident); ok && key.Name == "RefKind" {
						kind, ok := stringLit(kv.Value)
						if !ok && !insideHelper(file, kv.Pos()) {
							t.Errorf("%s: RefKind is not a string literal; the contract check cannot see it", fset.Position(kv.Pos()))
						}
						if ok {
							add(kind, kv.Pos())
						}
					}
				}
			case *ast.CallExpr:
				fn, ok := n.Fun.(*ast.Ident)
				if !ok {
					break
				}
				if at, ok := refKindHelpers[fn.Name]; ok && len(n.Args) > at {
					kind, ok := stringLit(n.Args[at])
					if !ok {
						t.Errorf("%s: %s reference kind is not a string literal", fset.Position(n.Pos()), fn.Name)
					} else {
						add(kind, n.Pos())
					}
				}
			}
			return true
		})
	}
	if len(sent) == 0 {
		t.Fatal("found no notification reference kinds: the check is broken")
	}
	var missing []string
	for kind, where := range sent {
		if !allowed[kind] {
			missing = append(missing, kind+" (sent at "+strings.Join(where, ", ")+")")
		}
	}
	sort.Strings(missing)
	for _, m := range missing {
		t.Errorf("ref.kind %s is not in contract/notifications.created.schema.json; the outbox would park it", m)
	}
}

func contractRefKinds(t *testing.T) map[string]bool {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("..", "..", "contract", "notifications.created.schema.json"))
	if err != nil {
		t.Fatal(err)
	}
	var schema struct {
		Properties struct {
			Ref struct {
				Properties struct {
					Kind struct {
						Enum []string `json:"enum"`
					} `json:"kind"`
				} `json:"properties"`
			} `json:"ref"`
		} `json:"properties"`
	}
	if err := json.Unmarshal(raw, &schema); err != nil {
		t.Fatal(err)
	}
	allowed := map[string]bool{}
	for _, k := range schema.Properties.Ref.Properties.Kind.Enum {
		allowed[k] = true
	}
	if len(allowed) == 0 {
		t.Fatal("the contract lists no ref kinds: the check is broken")
	}
	return allowed
}

func stringLit(e ast.Expr) (string, bool) {
	lit, ok := e.(*ast.BasicLit)
	if !ok || lit.Kind != token.STRING {
		return "", false
	}
	s, err := strconv.Unquote(lit.Value)
	return s, err == nil
}

// insideHelper says whether pos is in the body of a refKindHelpers function,
// where RefKind is that function's parameter.
func insideHelper(file *ast.File, pos token.Pos) bool {
	for _, d := range file.Decls {
		fn, ok := d.(*ast.FuncDecl)
		if ok && fn.Body != nil && fn.Body.Pos() <= pos && pos <= fn.Body.End() {
			_, helper := refKindHelpers[fn.Name.Name]
			return helper
		}
	}
	return false
}
