package repository

import (
	"strings"
	"testing"
)

// An account that asked to be deleted drops out of every feed and post list at once; reports still reach its posts until the purge.
func TestReadRulesHideDeletionPendingAuthors(t *testing.T) {
	for name, rule := range map[string]string{
		"notBlocked":  notBlocked,
		"visiblePost": visiblePost,
	} {
		if !strings.Contains(rule, "a.deletion_state = 'active'") {
			t.Errorf("%s lets a deletion_pending author's posts through", name)
		}
	}
}
