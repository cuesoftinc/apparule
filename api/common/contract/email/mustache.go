package email

import (
	"fmt"
	"regexp"
	"strings"
)

// The layout files use a small Mustache subset so the Go and Python services render one source with the same bytes:
// {{x}} escaped, {{{x}}} raw, {{#x}}...{{/x}} section, {{^x}}...{{/x}} inverted section, {{.}} the current value, a.b paths,
// and the flags _first and _last inside a list. Anything else is refused. notify/mustache.py is the twin of this file.

var tagPattern = regexp.MustCompile(`\{\{\{\s*([^{}]+?)\s*\}\}\}|\{\{([#^/]?)\s*([^{}]+?)\s*\}\}`)

type node struct {
	kind string // text, var, raw, section, inverted
	text string // text content or tag name
	kids []*node
}

func parse(src string) ([]*node, error) {
	root := &node{}
	stack := []*node{root}
	pos := 0
	for _, m := range tagPattern.FindAllStringSubmatchIndex(src, -1) {
		top := stack[len(stack)-1]
		if m[0] > pos {
			top.kids = append(top.kids, &node{kind: "text", text: src[pos:m[0]]})
		}
		pos = m[1]
		if m[2] >= 0 {
			top.kids = append(top.kids, &node{kind: "raw", text: src[m[2]:m[3]]})
			continue
		}
		sigil, name := src[m[4]:m[5]], src[m[6]:m[7]]
		switch sigil {
		case "":
			top.kids = append(top.kids, &node{kind: "var", text: name})
		case "#", "^":
			n := &node{kind: "section", text: name}
			if sigil == "^" {
				n.kind = "inverted"
			}
			top.kids = append(top.kids, n)
			stack = append(stack, n)
		case "/":
			if len(stack) == 1 || top.text != name {
				return nil, fmt.Errorf("email: unexpected {{/%s}}", name)
			}
			stack = stack[:len(stack)-1]
		}
	}
	if len(stack) != 1 {
		return nil, fmt.Errorf("email: section {{#%s}} is not closed", stack[len(stack)-1].text)
	}
	if pos < len(src) {
		root.kids = append(root.kids, &node{kind: "text", text: src[pos:]})
	}
	return root.kids, nil
}

type frame struct {
	value any
	flags map[string]bool
}

func lookup(frames []frame, name string) any {
	if name == "." {
		return frames[len(frames)-1].value
	}
	parts := strings.Split(name, ".")
	for i := len(frames) - 1; i >= 0; i-- {
		f := frames[i]
		if v, ok := f.flags[parts[0]]; ok {
			return v
		}
		m, ok := f.value.(map[string]any)
		if !ok {
			continue
		}
		cur, ok := m[parts[0]]
		if !ok {
			continue
		}
		for _, p := range parts[1:] {
			next, ok := cur.(map[string]any)
			if !ok {
				return nil
			}
			cur = next[p]
		}
		return cur
	}
	return nil
}

func truthy(v any) bool {
	switch x := v.(type) {
	case nil:
		return false
	case bool:
		return x
	case string:
		return x != ""
	case []any:
		return len(x) > 0
	}
	return true
}

var htmlEscaper = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;")

func text(v any) string {
	if s, ok := v.(string); ok {
		return s
	}
	return ""
}

func render(nodes []*node, frames []frame, escape bool, out *strings.Builder) {
	for _, n := range nodes {
		switch n.kind {
		case "text":
			out.WriteString(n.text)
		case "var", "raw":
			s := text(lookup(frames, n.text))
			if escape && n.kind == "var" {
				s = htmlEscaper.Replace(s)
			}
			out.WriteString(s)
		case "section":
			v := lookup(frames, n.text)
			if list, ok := v.([]any); ok {
				for i, item := range list {
					flags := map[string]bool{"_first": i == 0, "_last": i == len(list)-1}
					render(n.kids, append(frames, frame{value: item, flags: flags}), escape, out)
				}
			} else if truthy(v) {
				render(n.kids, append(frames, frame{value: v}), escape, out)
			}
		case "inverted":
			if !truthy(lookup(frames, n.text)) {
				render(n.kids, frames, escape, out)
			}
		}
	}
}
