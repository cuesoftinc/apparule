// Command appleissuer runs the local test Apple identity service so the whole
// Sign in with Apple flow can be tried without Apple keys. It is test-only and
// is never built into the production image. It prints the settings to give
// api/common and signs in one fixed test user.
package main

import (
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/auth/appletest"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:9099", "listen address")
	redirect := flag.String("redirect-uri", "http://localhost:3000/api/v1/auth/sso/apple/callback", "the callback the server registers with Apple")
	clientID := flag.String("client-id", "io.cuesoft.apparule.web.test", "test Services ID")
	flag.Parse()

	issuer, err := appletest.New(*clientID, "TESTTEAM01", "TESTKEY001")
	if err != nil {
		log.Fatal(err)
	}
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	issuer.BaseURL = "http://" + ln.Addr().String()
	key, err := issuer.ClientKeyPEM()
	if err != nil {
		log.Fatal(err)
	}
	fmt.Fprintf(os.Stderr, "Test Apple issuer on %s. Give api/common these settings:\n", issuer.BaseURL)
	fmt.Printf("APPLE_AUTH_BASE_URL=%s\nAPPLE_CLIENT_ID=%s\nAPPLE_TEAM_ID=%s\nAPPLE_KEY_ID=%s\nAPPLE_REDIRECT_URI=%s\nAPPLE_PRIVATE_KEY=%q\n",
		issuer.BaseURL, issuer.ClientID, issuer.TeamID, issuer.KeyID, *redirect, strings.TrimSpace(key))
	log.Fatal(http.Serve(ln, issuer.Handler()))
}
