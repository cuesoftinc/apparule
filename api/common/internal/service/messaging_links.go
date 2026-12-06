package service

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// A host label is letters, digits, underscore and hyphen in any script; a bare
// host is labels and a dot, then a two-letter-or-longer ending. The text is
// folded first (foldLinkText), so the dots and letters a reader takes for ASCII
// are ASCII here.
const (
	labelPart = `[\p{L}\p{N}_]`
	hostRe    = `(?:` + labelPart + `(?:[\p{L}\p{N}_-]*` + labelPart + `)?\.)+\p{L}{2,}`
)

// linkRe matches what a reader would tap: a scheme, an email address, an IP
// address, www, or a bare host.tld.
var linkRe = regexp.MustCompile(`(?i)(?:[a-z][a-z0-9+.-]{1,15}://\S+` +
	`|(?:mailto|tel|sms|sip|javascript|data|file|intent|whatsapp):\S+` +
	`|[\p{L}\p{N}._%+-]+@` + hostRe +
	`|\[[0-9a-f:.]{2,45}\](?::\d{1,5})?(?:[/?#]\S*)?` +
	`|(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?(?:[/?#]\S*)?` +
	`|` + hostRe + `(?:[/?#:]\S*)?)`)

// foldLinkText returns the runes a reader sees as the text's ASCII equivalent
// and, for each, the index of the rune it came from: invisible characters are
// dropped, the dots of other scripts become '.', and full-width and other
// compatibility forms take their plain shape.
func foldLinkText(in []rune) (folded []rune, from []int) {
	for i, r := range in {
		switch {
		case unicode.Is(unicode.Cf, r) || r == 0x034F || (r >= 0xFE00 && r <= 0xFE0F):
			continue
		case r == 0x3002 || r == 0xFF0E || r == 0xFF61 || r == 0x2024 || r == 0xFE52 || r == 0x0701 || r == 0x0702:
			folded, from = append(folded, '.'), append(from, i)
		case r < 0x80:
			folded, from = append(folded, r), append(from, i)
		default:
			for _, f := range norm.NFKC.String(string(r)) {
				folded, from = append(folded, f), append(from, i)
			}
		}
	}
	return folded, from
}

// stripLinks hides links in what a Requests folder shows (D71).
func stripLinks(s string) string {
	in := []rune(s)
	folded, from := foldLinkText(in)
	text := string(folded)
	spans := linkRe.FindAllStringIndex(text, -1)
	if len(spans) == 0 {
		return s
	}
	runeAt := make([]int, len(text)+1) // every byte offset to the folded rune it belongs to
	n := 0
	for off, r := range text {
		for k := 0; k < max(utf8.RuneLen(r), 1); k++ {
			runeAt[off+k] = n
		}
		n++
	}
	runeAt[len(text)] = n
	var b strings.Builder
	last := 0
	for _, sp := range spans {
		start, end := from[runeAt[sp[0]]], from[runeAt[sp[1]-1]]+1
		if start < last {
			start = last
		}
		if end <= start {
			continue
		}
		b.WriteString(string(in[last:start]))
		b.WriteString(linkRemoved)
		last = end
	}
	b.WriteString(string(in[last:]))
	return b.String()
}
