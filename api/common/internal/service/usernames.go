package service

import "strings"

// reservedUsernames are the names no account may take: a profile lives at
// /dashboard/{username}, so a name equal to an app page under /dashboard
// would open that page instead. The web keeps the same list
// (web/src/lib/reserved-usernames.ts).
var reservedUsernames = map[string]bool{
	"admin": true, "ads": true, "create": true, "designer": true, "earnings": true,
	"events": true, "explore": true, "live": true, "messages": true, "notifications": true,
	"orders": true, "profile": true, "reels": true, "review": true, "settings": true, "vault": true,
}

// usernameReserved reports whether name is an app page's name, in any case.
func usernameReserved(name string) bool {
	return reservedUsernames[strings.ToLower(name)]
}
