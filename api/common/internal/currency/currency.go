// Package currency writes an amount for a person: the currency symbol joined
// to the number (£85, ₦45,000, €120, $85), never an ISO code (ruling C60).
// Storage and APIs keep the ISO 4217 code and minor units; only display goes
// through here. The table and the golden cases are shared with the web and
// Flutter formatters (contract/currency).
package currency

import (
	"encoding/json"
	"sort"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/cuesoftinc/apparule/api/common/contract"
)

const (
	nbsp  = "\u00a0"
	minus = "\u2212"
)

type info struct {
	symbol    string // what a person sees; "$" alone for the dollar
	qualified string // what a person sees where two currencies share a symbol
	exponent  int
}

// table is the canonical currency table (contract/currency/currencies.json),
// shared with the web and Flutter formatters. A currency CLDR has no symbol
// for keeps its code as the symbol; the table lists those as symbolSource
// "code".
var table = load()

func load() map[string]info {
	raw, err := contract.Currency.ReadFile("currency/currencies.json")
	if err != nil {
		panic(err)
	}
	var doc struct {
		Currencies []struct {
			Code          string `json:"code"`
			Symbol        string `json:"symbol"`
			Disambiguated string `json:"disambiguated"`
			Exponent      int    `json:"exponent"`
		} `json:"currencies"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		panic(err)
	}
	out := make(map[string]info, len(doc.Currencies))
	for _, c := range doc.Currencies {
		out[c.Code] = info{c.Symbol, c.Disambiguated, c.Exponent}
	}
	return out
}

func normalize(code string) string { return strings.ToUpper(strings.TrimSpace(code)) }

// Option changes how Format writes a symbol.
type Option func(*options)

type options struct{ qualified bool }

// Disambiguated writes US$, CA$, A$ or JP¥ for the currencies that share a
// plain symbol. Use it only where two currencies with the same plain symbol
// are on one screen or message (Clash says when); everywhere else a dollar
// is "$" alone.
func Disambiguated() Option { return func(o *options) { o.qualified = true } }

func lookup(code string) (info, bool) {
	i, ok := table[normalize(code)]
	return i, ok
}

// Known reports whether code is a currency the app displays.
func Known(code string) bool { _, ok := lookup(code); return ok }

// Codes lists the supported ISO 4217 codes, sorted.
func Codes() []string {
	out := make([]string, 0, len(table))
	for c := range table {
		out = append(out, c)
	}
	sort.Strings(out)
	return out
}

// Exponent is the number of minor-unit digits (2 for pence, 0 for yen).
func Exponent(code string) int {
	if i, ok := lookup(code); ok {
		return i.exponent
	}
	return 2
}

// Symbol is what a person reads for code. A code outside the table is
// returned as is; the guard test keeps every stored currency in the table.
func Symbol(code string, opts ...Option) string {
	var o options
	for _, f := range opts {
		f(&o)
	}
	i, ok := lookup(code)
	switch {
	case !ok:
		return normalize(code)
	case o.qualified:
		return i.qualified
	}
	return i.symbol
}

// Clash reports whether two of codes are different currencies that share a
// plain symbol, the case where Disambiguated is needed.
func Clash(codes ...string) bool {
	seen := map[string]string{}
	for _, c := range codes {
		i, ok := lookup(c)
		if !ok {
			continue
		}
		c = normalize(c)
		if prev, dup := seen[i.symbol]; dup && prev != c {
			return true
		}
		seen[i.symbol] = c
	}
	return false
}

// Format writes an amount in minor units: the symbol joined to the number,
// thousands grouped with commas, the fraction only when it is not zero. A
// symbol that ends in a letter (KSh, R, CFA, AED) is followed by a no-break
// space, as CLDR's currency spacing writes it.
func Format(minor int64, code string, opts ...Option) string {
	exp := Exponent(code)
	neg := minor < 0
	u := uint64(minor)
	if neg {
		u = -u
	}
	div := uint64(1)
	for i := 0; i < exp; i++ {
		div *= 10
	}
	s := strconv.FormatUint(u/div, 10)
	for i := len(s) - 3; i > 0; i -= 3 {
		s = s[:i] + "," + s[i:]
	}
	if frac := u % div; frac != 0 {
		s += "." + leftPad(strconv.FormatUint(frac, 10), exp)
	}
	sym := Symbol(code, opts...)
	if last, _ := utf8.DecodeLastRuneInString(sym); unicode.IsLetter(last) {
		sym += nbsp
	}
	if neg {
		return minus + sym + s
	}
	return sym + s
}

func leftPad(s string, n int) string {
	if len(s) >= n {
		return s
	}
	return strings.Repeat("0", n-len(s)) + s
}
