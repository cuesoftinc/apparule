// Package currency writes an amount for a person: the currency symbol joined
// to the number (£85, ₦45,000, €120, $85), never an ISO code (ruling C60).
// Storage and APIs keep the ISO 4217 code and minor units; only display goes
// through here.
package currency

import (
	"sort"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

const nbsp = " "

type info struct {
	symbol    string // what a person sees; "$" alone for the dollar
	qualified string // what a person sees where two currencies share symbol
	exponent  int
}

// table covers every currency the app prices in (C37, C47) plus CAD and AUD,
// the dollars a UK or Australian designer brings. A currency whose symbol is
// its own code (AED) has no distinct symbol in CLDR and keeps the code.
var table = map[string]info{
	"NGN": {"₦", "₦", 2},
	"GHS": {"GH₵", "GH₵", 2},
	"KES": {"KSh", "KSh", 2},
	"ZAR": {"R", "R", 2},
	"XOF": {"CFA", "CFA", 0},
	"USD": {"$", "US$", 2},
	"CAD": {"$", "CA$", 2},
	"AUD": {"$", "A$", 2},
	"GBP": {"£", "£", 2},
	"EUR": {"€", "€", 2},
	"AED": {"AED", "AED", 2},
	"KRW": {"₩", "₩", 0},
	"JPY": {"¥", "JP¥", 0},
}

// Option changes how Format writes a symbol.
type Option func(*options)

type options struct{ qualified bool }

// Disambiguated writes US$, CA$, A$ or JP¥ for the currencies that share a
// plain symbol. Use it only where two currencies with the same plain symbol
// are on one screen or message (Clash says when); everywhere else a dollar
// is "$" alone.
func Disambiguated() Option { return func(o *options) { o.qualified = true } }

func lookup(code string) (info, bool) {
	i, ok := table[strings.ToUpper(code)]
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
		return strings.ToUpper(code)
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
		c = strings.ToUpper(c)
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
		return "-" + sym + s
	}
	return sym + s
}

func leftPad(s string, n int) string {
	if len(s) >= n {
		return s
	}
	return strings.Repeat("0", n-len(s)) + s
}
