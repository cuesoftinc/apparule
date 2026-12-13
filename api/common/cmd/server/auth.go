package main

import (
	"fmt"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/proof"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// buildVerifier makes the proof verifier; a test swaps it to show a verifier
// that does not match the settings stops the server.
var buildVerifier = proof.FromConfig

// newAuthHandler builds the sign-in handler with the proof check the settings
// describe, and refuses to start when the check built is not that one: a
// handler whose verifier was lost would otherwise let every code request
// through unchecked.
func newAuthHandler(cfg *config.Config, svc handler.AuthService, store ratelimit.SSOStore, google handler.GoogleClient, db *repository.DB, limiter *ratelimit.Limiter) (*handler.AuthHandler, error) {
	verifier := buildVerifier(cfg.HumanProof, db, store, ratelimit.NewProofGuard(limiter))
	if err := verifier.Ready(cfg.HumanProof); err != nil {
		return nil, fmt.Errorf("human proof: %w", err)
	}
	return handler.NewAuthHandler(cfg, svc, store, google).WithProof(verifier), nil
}
