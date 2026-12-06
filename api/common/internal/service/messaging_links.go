package service

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/cases"
	"golang.org/x/text/unicode/norm"
)

// A host label is letters, digits, combining marks, underscore and hyphen in
// any script; a bare host is labels and a dot, then an ending of two or more
// letters (marks allowed) or a punycode ending. The text is folded first
// (foldLinkText), so the dots and letters a reader takes for ASCII are ASCII here.
const (
	labelPart = `[\p{L}\p{N}\p{M}_]`
	hostRe    = `(?:` + labelPart + `(?:[\p{L}\p{N}\p{M}_-]*` + labelPart + `)?\.)+(?:xn--[a-z0-9-]+|(?:\p{L}\p{M}*){2,})`
)

// linkRe matches what a reader would tap: a scheme, an email address, an IP
// address, www, or a bare host.tld.
var linkRe = regexp.MustCompile(`(?i)(?:[a-z][a-z0-9+.-]{1,15}://\S+` +
	`|(?:mailto|tel|sms|sip|javascript|data|file|intent|whatsapp):\S+` +
	`|[\p{L}\p{N}._%+-]+@` + hostRe +
	`|\[[0-9a-f:.]{2,45}\](?::\d{1,5})?(?:[/?#]\S*)?` +
	`|(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?(?:[/?#]\S*)?` +
	`|` + hostRe + `(?:[/?#:]\S*)?)`)

// invisibleRune reports a rune a reader never sees: any default-ignorable code
// point (a format character, a combining grapheme joiner, a variation selector of
// any plane, a Khmer inherent vowel, a Hangul filler), which a browser's address
// bar ignores as well.
func invisibleRune(r rune) bool {
	return unicode.Is(unicode.Cf, r) || unicode.Is(unicode.Variation_Selector, r) || unicode.Is(unicode.Other_Default_Ignorable_Code_Point, r)
}

// dotRune reports a rune a reader takes for a full stop: the dots of other
// scripts, which NFKC leaves as they are or composes to one another.
func dotRune(r rune) bool {
	switch r {
	case 0x3002, 0xFF0E, 0xFF61, 0x2024, 0xFE52, 0xFE12, 0x0701, 0x0702:
		return true
	}
	return false
}

// foldLinkText returns the runes a reader sees as the text's ASCII equivalent
// and, for each, the span of input runes it came from: invisible characters are
// dropped, decomposed, full-width and other compatibility forms take their
// composed plain shape, a base letter and its marks together, and the dots of
// other scripts become '.' on the composed text, so a character that only
// composes to a dot is one too.
func foldLinkText(in []rune) (folded []rune, start, end []int) {
	pre := make([]rune, 0, len(in))
	at := make([]int, 0, len(in))
	for i, r := range in {
		if invisibleRune(r) {
			continue
		}
		pre, at = append(pre, r), append(at, i)
	}
	text := string(pre)
	pos, idx := 0, 0
	for pos < len(text) {
		n := norm.NFKC.NextBoundaryInString(text[pos:], true)
		if n <= 0 {
			n = len(text) - pos
		}
		chunk := text[pos : pos+n]
		runes := utf8.RuneCountInString(chunk)
		from, to := at[idx], at[idx+runes-1]+1
		for _, f := range norm.NFKC.String(chunk) {
			switch {
			case invisibleRune(f):
				continue
			case f == '.' || dotRune(f):
				f = '.'
			}
			folded, start, end = append(folded, f), append(start, from), append(end, to)
		}
		pos += n
		idx += runes
	}
	return folded, start, end
}

// linkTail reports a rune that would stay glued to the end of a link as
// residue: the rest of a label the pattern stopped inside.
func linkTail(r rune) bool {
	return unicode.IsLetter(r) || unicode.IsNumber(r) || unicode.IsMark(r) || r == '_' || r == '-'
}

// stripLinks hides links in what a Requests folder shows (D71).
func stripLinks(s string) string {
	in := []rune(s)
	folded, start, end := foldLinkText(in)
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
		first, final := runeAt[sp[0]], runeAt[sp[1]-1]
		for final+1 < len(folded) && linkTail(folded[final+1]) {
			final++
		}
		from, to := start[first], end[final]
		if from < last {
			from = last
		}
		if to <= from {
			continue
		}
		b.WriteString(string(in[last:from]))
		b.WriteString(linkRemoved)
		last = to
	}
	b.WriteString(string(in[last:]))
	return b.String()
}

// foldedText is the text as a reader sees it, in lower case: invisible characters
// dropped, compatibility and full-width forms composed, other scripts' dots as '.',
// then case-folded and composed once more. stripLinks and the live room's payment
// filter share this normaliser.
func foldedText(s string) string {
	folded, _, _ := foldLinkText([]rune(s))
	return norm.NFKC.String(cases.Fold().String(string(folded)))
}
