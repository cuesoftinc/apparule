package service

import "net/http"

// refuseOwnCase is the one check every staff decision makes before it changes anything: a staff member who is a party
// to the case (the shopper or designer of the order, the owner of what was reported or the person who reported it, the
// account being verified, the advertiser, the paused designer) never decides it. parties are account ids; an empty one
// names nobody.
func refuseOwnCase(p *Principal, parties ...string) error {
	if p == nil || p.AccountID == "" {
		return nil
	}
	for _, a := range parties {
		if a != "" && a == p.AccountID {
			return newErr(http.StatusForbidden, "own_case", "Staff can't decide a case they are part of")
		}
	}
	return nil
}
