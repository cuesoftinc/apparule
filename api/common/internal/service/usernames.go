package service

import "strings"

// reservedUsernames are the names no account may take: a profile lives at
// /dashboard/{username} and its public address is /{username}, so a name
// equal to an app page under /dashboard, or to a route or file at the site
// root, would open that instead. The web keeps the same list
// (web/src/lib/reserved-usernames.ts).
var reservedUsernames = map[string]bool{
	"_next": true, "admin": true, "ads": true, "api": true, "auth": true, "bookings": true, "cloud": true, "create": true,
	"dashboard": true, "designer": true, "designers": true, "dev": true, "discover": true, "docs": true, "earnings": true,
	"events": true, "explore": true, "favicon.ico": true, "fonts": true, "icon.svg": true, "live": true,
	"llms.txt": true, "manifest.webmanifest": true, "measure": true, "messages": true, "models": true, "notifications": true,
	"orders": true, "press": true, "privacy": true, "profile": true, "reels": true, "review": true, "robots.txt": true,
	"settings": true, "signin": true, "sitemap.xml": true, "stories": true, "studio": true, "support": true, "tickets": true, "vault": true, "wholesale": true,
}

// usernameReserved reports whether name is an app page's or a root route's name, in any case.
func usernameReserved(name string) bool {
	return reservedUsernames[strings.ToLower(name)]
}
