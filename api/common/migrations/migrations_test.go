package migrations

import (
	"io/fs"
	"regexp"
	"sort"
	"testing"
)

// Migrations apply in file-name order, so two branches that each add the next number merge into an ambiguous
// order. These prefixes already repeat in the history and cannot be renamed (the deployed databases key on the
// full file name); no other prefix may repeat.
var repeatedBefore = map[string]bool{"0005": true, "0007": true, "0062": true, "0063": true, "0082": true, "0128": true, "0131": true}

func TestNoNewMigrationNumberRepeats(t *testing.T) {
	names, err := fs.Glob(files, "*.sql")
	if err != nil {
		t.Fatal(err)
	}
	sort.Strings(names)
	prefix := regexp.MustCompile(`^(\d{4})_.+\.sql$`)
	seen := map[string]string{}
	for _, name := range names {
		m := prefix.FindStringSubmatch(name)
		if m == nil {
			t.Errorf("%s: a migration is named NNNN_name.sql", name)
			continue
		}
		if first, dup := seen[m[1]]; dup && !repeatedBefore[m[1]] {
			t.Errorf("%s repeats the number of %s: take the next free number", name, first)
		}
		seen[m[1]] = name
	}
}
