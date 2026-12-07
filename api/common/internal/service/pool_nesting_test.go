package service_test

import (
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// poolOpeners are the calls that take a pooled connection and run a function inside it.
var poolOpeners = map[string]bool{"AsSystem": true, "AsAccount": true, "AsAnonymous": true, "as": true}

// The staging pool is one connection (pool_max_conns=1): a function run inside one of these calls that opens
// another waits on the connection it is holding until the request's deadline, and starves every other request.
func TestNoTransactionOpensAnotherInsideItself(t *testing.T) {
	fset := token.NewFileSet()
	scanned, nested := 0, []string{}
	err := filepath.Walk("..", func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		file, err := parser.ParseFile(fset, path, nil, 0)
		if err != nil {
			return err
		}
		scanned++
		var walk func(n ast.Node, outer string)
		walk = func(n ast.Node, outer string) {
			ast.Inspect(n, func(c ast.Node) bool {
				call, ok := c.(*ast.CallExpr)
				if !ok {
					return true
				}
				sel, ok := call.Fun.(*ast.SelectorExpr)
				if !ok || !poolOpeners[sel.Sel.Name] {
					return true
				}
				if outer != "" {
					nested = append(nested, fset.Position(call.Pos()).String()+": "+sel.Sel.Name+" inside "+outer)
				}
				for _, arg := range call.Args {
					if lit, ok := arg.(*ast.FuncLit); ok {
						walk(lit.Body, sel.Sel.Name)
					} else {
						walk(arg, outer)
					}
				}
				return false
			})
		}
		walk(file, "")
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("scanned %d files", scanned)
	if scanned < 50 {
		t.Fatalf("scanned %d files, want the whole internal tree", scanned)
	}
	for _, n := range nested {
		t.Errorf("nested transaction: %s", n)
	}
}
