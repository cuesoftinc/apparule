package outbox

import "testing"

func TestTheUnsettledLookIsBoundedAt1000Rows(t *testing.T) {
	if unsettledLimit != 1000 {
		t.Fatalf("unsettledLimit = %d; want 1000", unsettledLimit)
	}
}
