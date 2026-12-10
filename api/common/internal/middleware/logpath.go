package middleware

import (
	"context"
	"net/http"
	"regexp"
	"strings"
)

// secretWildcards are path value names that would carry a credential, and
// the signed ad serve id. No route puts a credential in its path (the
// parent's approval token and a device's push token travel in the body;
// router.TestNoRouteCarriesACredentialInItsPath), since the load balancer
// logs the raw path; should a name here appear it is logged as its wildcard,
// never as the value (engineering.md §5).
var secretWildcards = map[string]bool{"token": true, "code": true, "secret": true, "serve_id": true}

// SecretWildcard reports whether a route wildcard carries a credential.
func SecretWildcard(name string) bool { return secretWildcards[name] }

var wildcardRE = regexp.MustCompile(`\{([a-z_]+)(\.\.\.)?\}`)

// unmatchedSegment is the longest path segment an unmatched request logs as
// is; anything longer may be a token and is logged as "*".
const unmatchedSegment = 24

const routeKey ctxKey = 200

// route is the per-request record the request line reads after the handler
// ran: the request the mux matched and the account that signed in.
type route struct {
	r       *http.Request
	account string
}

// Route records the request a ServeMux matched, so the request line logs its
// route template instead of the raw path. Every handler the router serves
// is wrapped in it.
func Route(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if rt, ok := r.Context().Value(routeKey).(*route); ok {
			rt.r = r
		}
		next.ServeHTTP(w, r)
	})
}

func withRoute(ctx context.Context) (context.Context, *route) {
	rt := &route{}
	return context.WithValue(ctx, routeKey, rt), rt
}

// RouteOf is the matched route template ("" when nothing matched) and the
// path to log: the template with its values filled in, except the secret
// ones. An unmatched path logs every long segment as "*".
func RouteOf(r *http.Request) (template, path string) {
	if r.Pattern == "" || strings.HasSuffix(r.Pattern, "/") {
		return "", maskLong(r.URL.Path)
	}
	_, tmpl, ok := strings.Cut(r.Pattern, " ")
	if !ok {
		tmpl = r.Pattern
	}
	path = wildcardRE.ReplaceAllStringFunc(tmpl, func(m string) string {
		name := wildcardRE.FindStringSubmatch(m)[1]
		if secretWildcards[name] {
			return m
		}
		if v := r.PathValue(name); v != "" {
			return maskLong(v)
		}
		return m
	})
	return r.Pattern, path
}

func maskLong(p string) string {
	parts := strings.Split(p, "/")
	for i, s := range parts {
		if len(s) > unmatchedSegment {
			parts[i] = "*"
		}
	}
	return strings.Join(parts, "/")
}
