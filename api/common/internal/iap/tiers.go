// Package iap checks Apple In-App Purchase transactions for promotion. A
// boost bought on iOS is a consumable product with a fixed price (Apple
// guideline 3.1.1); tiers.json is the one place that names the products and
// the budget each credits.
package iap

import (
	_ "embed"
	"encoding/json"
	"fmt"
)

//go:embed tiers.json
var tiersJSON []byte

// Currency is the currency every tier budget is credited in.
const Currency = "USD"

// Tier is one consumable product: buying it credits BudgetMinor (USD cents).
type Tier struct {
	Tier        int    `json:"tier"`
	ProductID   string `json:"product_id"`
	BudgetMinor int64  `json:"budget_minor"`
	// Price is the App Store Connect USD base price; the storefront price a
	// buyer sees is Apple's own and is read from StoreKit, never from here.
	Price string `json:"price"`
}

type table struct {
	Currency      string `json:"currency"`
	BaseTerritory string `json:"base_territory"`
	Tiers         []Tier `json:"tiers"`
}

var tiers = mustLoad()

func mustLoad() table {
	var t table
	if err := json.Unmarshal(tiersJSON, &t); err != nil || t.Currency != Currency || len(t.Tiers) == 0 {
		panic(fmt.Sprintf("iap: tiers.json is invalid: %v", err))
	}
	seenProduct, seenBudget := map[string]bool{}, map[int64]bool{}
	for _, x := range t.Tiers {
		if x.ProductID == "" || x.BudgetMinor <= 0 || seenProduct[x.ProductID] || seenBudget[x.BudgetMinor] {
			panic("iap: tiers.json has a bad or repeated tier")
		}
		seenProduct[x.ProductID], seenBudget[x.BudgetMinor] = true, true
	}
	return t
}

// Tiers is every promotion tier, smallest first.
func Tiers() []Tier { return append([]Tier(nil), tiers.Tiers...) }

// ByProduct finds the tier a product id names.
func ByProduct(productID string) (Tier, bool) {
	for _, t := range tiers.Tiers {
		if t.ProductID == productID {
			return t, true
		}
	}
	return Tier{}, false
}

// ByBudget finds the tier that credits exactly budgetMinor.
func ByBudget(budgetMinor int64) (Tier, bool) {
	for _, t := range tiers.Tiers {
		if t.BudgetMinor == budgetMinor {
			return t, true
		}
	}
	return Tier{}, false
}
