// Command mintsession prints a signed-in session for a test account of the
// local compose stack, so a browser or API test starts signed in without the
// Google or emailed-code flow (make mint-session). It is test-only: it is not
// built into any image (the Dockerfile lists the commands it ships), it needs
// MINT_SESSION_CONFIRM=local-test, and it refuses any database but the local one.
//
//	MINT_SESSION_CONFIRM=local-test DATABASE_URL=... JWT_SECRET=... go run ./cmd/mintsession -email ada@example.test [-username ada] [-designer [-country US]]
//
// It prints {"account_id","username","access_token","created"}; send the token
// as `Authorization: Bearer <token>` or as the session cookie's value.
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/sessionmint"
)

func main() {
	email := flag.String("email", "", "the account's email address (created when new)")
	username := flag.String("username", "", "username for a new account (default: the address before the @)")
	designer := flag.Bool("designer", false, "a new account is a designer with verified payout details")
	country := flag.String("country", "", "a new designer's country, ISO 3166 alpha-2 (default NG: Paystack, naira)")
	flag.Parse()

	cfg, err := sessionmint.FromEnv(os.Getenv)
	if err != nil {
		fmt.Fprintln(os.Stderr, "mintsession refused:", err)
		os.Exit(2)
	}
	ctx := context.Background()
	db, err := repository.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		fmt.Fprintln(os.Stderr, "mintsession failed:", err)
		os.Exit(1)
	}
	defer db.Close()
	minted, err := sessionmint.Mint(ctx, db, cfg, sessionmint.Account{Email: *email, Username: *username, Designer: *designer, Country: *country}, time.Now())
	if err != nil {
		fmt.Fprintln(os.Stderr, "mintsession failed:", err)
		os.Exit(1)
	}
	if err := json.NewEncoder(os.Stdout).Encode(minted); err != nil {
		fmt.Fprintln(os.Stderr, "mintsession failed:", err)
		os.Exit(1)
	}
}
