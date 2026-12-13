package main

import (
	"os"
	"strings"
	"testing"
)

// The command signs sessions without a sign-in, so no image may carry it.
func TestNoImageShipsTheCommand(t *testing.T) {
	for _, file := range []string{"../../Dockerfile", "../../../../docker-compose.yml"} {
		raw, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(raw), "mintsession") {
			t.Fatalf("%s names mintsession: the command is test-only and stays out of every image", file)
		}
	}
	dockerfile, _ := os.ReadFile("../../Dockerfile")
	if !strings.Contains(string(dockerfile), "./cmd/server") || strings.Contains(string(dockerfile), "./cmd/...") {
		t.Fatal("the Dockerfile must build the commands it ships by name, never a wildcard that would take mintsession")
	}
}
