package iap_test

import (
	"encoding/json"
	"errors"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/iap/iaptest"
)

const bundle = "io.cuesoft.apparule"

var now = time.Date(2026, 12, 10, 9, 0, 0, 0, time.UTC)

func tx(mutate func(*iap.Transaction)) iap.Transaction {
	t := iap.Transaction{TransactionID: "2000000111", OriginalTransactionID: "2000000111", BundleID: bundle,
		ProductID: "io.cuesoft.apparule.promo.tier2", Type: "Consumable", Environment: iap.Production, Quantity: 1}
	if mutate != nil {
		mutate(&t)
	}
	return t
}

func TestTiersMapBudgetsAndProducts(t *testing.T) {
	seen := map[string]bool{}
	for _, tier := range iap.Tiers() {
		if !strings.HasPrefix(tier.ProductID, bundle+".") || seen[tier.ProductID] {
			t.Fatalf("bad or repeated product id %q", tier.ProductID)
		}
		seen[tier.ProductID] = true
		byProduct, ok := iap.ByProduct(tier.ProductID)
		if !ok || byProduct != tier {
			t.Fatalf("ByProduct(%q) = %+v", tier.ProductID, byProduct)
		}
		byBudget, ok := iap.ByBudget(tier.BudgetMinor)
		if !ok || byBudget != tier {
			t.Fatalf("ByBudget(%d) = %+v", tier.BudgetMinor, byBudget)
		}
	}
	if _, ok := iap.ByProduct("io.cuesoft.apparule.promo.tier99"); ok {
		t.Fatal("an unknown product mapped to a tier")
	}
	if _, ok := iap.ByBudget(1234); ok {
		t.Fatal("a budget that is no tier mapped to one")
	}
	// The smallest tier covers the minimum USD budget of both placements ($12).
	if first := iap.Tiers()[0]; first.BudgetMinor < 1200 {
		t.Fatalf("the smallest tier %d is under the minimum budget", first.BudgetMinor)
	}
}

func TestAppleRootIsTheRealG3(t *testing.T) {
	v, err := iap.NewVerifier(bundle, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := len(v.Roots.Subjects()); got != 1 { //nolint:staticcheck // counting the one embedded root
		t.Fatalf("roots = %d", got)
	}
}

func TestValidTransaction(t *testing.T) {
	is := iaptest.New(now, true)
	got, err := is.Verifier(bundle, false).Transaction(is.Transaction(tx(nil)))
	if err != nil || got.TransactionID != "2000000111" || got.ProductID != "io.cuesoft.apparule.promo.tier2" {
		t.Fatalf("got %+v, %v", got, err)
	}
}

func TestTransactionRefusals(t *testing.T) {
	is := iaptest.New(now, true)
	other := iaptest.New(now, true)
	v := is.Verifier(bundle, false)
	good := is.Transaction(tx(nil))
	parts := strings.Split(good, ".")
	body := strings.Split(is.Transaction(tx(func(x *iap.Transaction) { x.ProductID = "io.cuesoft.apparule.promo.tier6" })), ".")[1]
	tampered := parts[0] + "." + body + "." + parts[2]
	tests := []struct {
		name   string
		token  string
		verify func(string) (*iap.Transaction, error)
		want   error
	}{
		{"wrong bundle", is.Transaction(tx(func(x *iap.Transaction) { x.BundleID = "com.other.app" })), v.Transaction, iap.ErrWrongBundle},
		{"bad signature", tampered, v.Transaction, iap.ErrBadJWS},
		{"signed by another root", other.Transaction(tx(nil)), v.Transaction, iap.ErrBadJWS},
		{"sandbox in production", is.Transaction(tx(func(x *iap.Transaction) { x.Environment = iap.Sandbox })), v.Transaction, iap.ErrWrongEnvironment},
		{"xcode in production", is.Transaction(tx(func(x *iap.Transaction) { x.Environment = iap.Xcode })), v.Transaction, iap.ErrWrongEnvironment},
		{"not a jws", "abc.def", v.Transaction, iap.ErrBadJWS},
		{"empty", "", v.Transaction, iap.ErrBadJWS},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if _, err := tt.verify(tt.token); !errors.Is(err, tt.want) {
				t.Fatalf("err = %v, want %v", err, tt.want)
			}
		})
	}
}

func TestLapsedCertificatesAreRefused(t *testing.T) {
	is := iaptest.New(now, true)
	late := is.Verifier(bundle, false)
	late.Now = func() time.Time { return now.Add(7 * 24 * time.Hour) }
	if _, err := late.Transaction(is.Transaction(tx(nil))); !errors.Is(err, iap.ErrBadJWS) {
		t.Fatalf("err = %v", err)
	}
}

func TestChainWithoutAppleMarkersIsRefused(t *testing.T) {
	plain := iaptest.New(now, false)
	if _, err := plain.Verifier(bundle, false).Transaction(plain.Transaction(tx(nil))); !errors.Is(err, iap.ErrBadJWS) {
		t.Fatalf("a chain that is not Apple's receipt chain verified: %v", err)
	}
}

func TestSandboxAcceptedOnlyWhenAllowed(t *testing.T) {
	is := iaptest.New(now, true)
	sandbox := is.Transaction(tx(func(x *iap.Transaction) { x.Environment = iap.Sandbox }))
	if _, err := is.Verifier(bundle, true).Transaction(sandbox); err != nil {
		t.Fatalf("staging refused a sandbox transaction: %v", err)
	}
}

func TestNotification(t *testing.T) {
	is := iaptest.New(now, true)
	v := is.Verifier(bundle, false)
	signedTx := is.Transaction(tx(nil))
	n, got, err := v.Notification(is.Notification("n-1", "REFUND", "", bundle, iap.Production, signedTx))
	if err != nil || n.NotificationType != "REFUND" || got == nil || got.TransactionID != "2000000111" {
		t.Fatalf("n=%+v tx=%+v err=%v", n, got, err)
	}
	if _, _, err := v.Notification(is.Notification("n-2", "REFUND", "", "com.other.app", iap.Production, signedTx)); !errors.Is(err, iap.ErrWrongBundle) {
		t.Fatalf("other bundle: %v", err)
	}
	if _, _, err := v.Notification(is.Notification("n-3", "REFUND", "", bundle, iap.Sandbox, signedTx)); !errors.Is(err, iap.ErrWrongEnvironment) {
		t.Fatalf("sandbox: %v", err)
	}
	if _, _, err := v.Notification(is.Notification("n-4", "REFUND", "", bundle, iap.Production, signedTx) + "x"); !errors.Is(err, iap.ErrBadJWS) {
		t.Fatalf("bad signature: %v", err)
	}
}

// The StoreKit configuration the iOS project tests against is generated from tiers.json.
func TestStoreKitFileMatchesTiers(t *testing.T) {
	raw, err := os.ReadFile("../../../../mobile/flutter/ios/Products.storekit")
	if err != nil {
		t.Fatal(err)
	}
	var f struct {
		Products []struct {
			ProductID    string `json:"productID"`
			DisplayPrice string `json:"displayPrice"`
			Type         string `json:"type"`
		} `json:"products"`
	}
	if err := json.Unmarshal(raw, &f); err != nil {
		t.Fatal(err)
	}
	if len(f.Products) != len(iap.Tiers()) || len(f.Products) == 0 {
		t.Fatalf("%d storekit products, %d tiers: run make iap-storekit", len(f.Products), len(iap.Tiers()))
	}
	for _, p := range f.Products {
		tier, ok := iap.ByProduct(p.ProductID)
		if !ok || tier.Price != p.DisplayPrice || p.Type != "Consumable" {
			t.Errorf("%s: %+v does not match tiers.json: run make iap-storekit", p.ProductID, p)
		}
	}
}
