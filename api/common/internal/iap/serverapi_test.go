package iap_test

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/iap/iaptest"
)

func TestServerAPILooksTheTransactionUpAtApple(t *testing.T) {
	apple := iaptest.New(time.Now(), true)
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	der, _ := x509.MarshalPKCS8PrivateKey(key)
	pemKey := strings.ReplaceAll(string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})), "\n", `\n`)

	var auth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		switch r.URL.Path {
		case "/inApps/v1/transactions/2000000111":
			signed := apple.Transaction(iap.Transaction{TransactionID: "2000000111", BundleID: bundle, ProductID: "io.cuesoft.apparule.promo.tier2",
				Type: "Consumable", Environment: iap.Production, Quantity: 1, RevocationDate: time.Now().UnixMilli()})
			_, _ = w.Write([]byte(`{"signedTransactionInfo":"` + signed + `"}`))
		case "/inApps/v1/transactions/404":
			w.WriteHeader(http.StatusNotFound)
		default:
			w.WriteHeader(http.StatusInternalServerError)
		}
	}))
	defer srv.Close()

	api, err := iap.NewServerAPI("issuer", "KEYID", pemKey, apple.Verifier(bundle, false))
	if err != nil {
		t.Fatal(err)
	}
	api.Production = srv.URL
	got, err := api.Transaction(context.Background(), "2000000111", iap.Production)
	if err != nil || got.RevocationDate == 0 || !strings.HasPrefix(auth, "Bearer ") || strings.Count(auth, ".") != 2 {
		t.Fatalf("%+v %v %q", got, err, auth)
	}
	if _, err := api.Transaction(context.Background(), "404", iap.Production); !errors.Is(err, iap.ErrUnknownTransaction) {
		t.Fatalf("404: %v", err)
	}
	if _, err := api.Transaction(context.Background(), "500", iap.Production); err == nil || errors.Is(err, iap.ErrUnknownTransaction) {
		t.Fatalf("500: %v", err)
	}
	for _, args := range [][3]string{{"", "k", pemKey}, {"i", "", pemKey}, {"i", "k", ""}, {"i", "k", "nope"}} {
		if _, err := iap.NewServerAPI(args[0], args[1], args[2], nil); err == nil {
			t.Errorf("accepted %v", args[:2])
		}
	}
}
