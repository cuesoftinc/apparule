package email

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
)

func TestBrandAssetsMatchTheirSources(t *testing.T) {
	same := func(got []byte, source string) {
		t.Helper()
		want, err := os.ReadFile(filepath.FromSlash(source))
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.Equal(got, want) {
			t.Errorf("embedded copy differs from %s", source)
		}
	}
	same(HeaderPNG(), "../../../../web/public/email/header.png")
	for _, f := range []string{"PlusJakartaSans-Regular", "PlusJakartaSans-SemiBold", "PlusJakartaSans-Bold", "SpaceGrotesk-Bold"} {
		same(Font(f), "../../../../mobile/flutter/assets/fonts/"+f+".ttf")
	}
}

func TestBrandTokensReadBrandJSON(t *testing.T) {
	b := BrandTokens()
	if b.Line == "" || len(b.Addresses) != 2 || b.Light.Accent != "#6D5BE8" || b.Mailbox == "" {
		t.Fatalf("brand tokens: %+v", b)
	}
}
