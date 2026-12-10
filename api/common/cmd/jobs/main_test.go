package main

import (
	"context"
	"strings"
	"testing"
)

func TestStaffCommandUsage(t *testing.T) {
	for _, args := range [][]string{{}, {"grant"}, {"promote", "a@b.c"}, {"grant", "a@b.c", "extra"}} {
		err := runStaff(context.Background(), nil, args)
		if err == nil || !strings.Contains(err.Error(), "usage: jobs staff grant|revoke <email>") {
			t.Errorf("%v: %v", args, err)
		}
	}
}
