package main

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/localseed"
)

func TestSandboxOptionsCarryTheReelsDir(t *testing.T) {
	o := sandboxOptions(&localseed.Config{ImagesDir: "i", GarmentsDir: "g", ReelsDir: "r"}, nil)
	if o.ReelsDir != "r" || o.ImagesDir != "i" || o.GarmentsDir != "g" || !o.Sandbox {
		t.Fatalf("options = %+v", o)
	}
}
