package sessionmint

import "testing"

func TestDefaultUsernameKeepsToTheAllowedCharacters(t *testing.T) {
	for in, want := range map[string]string{
		"ada@example.test":                           "ada",
		"journey-customer@apparule.test":             "journey.customer",
		"Mixed_Case+tag@example.test":                "mixed_case.tag",
		"averyveryverylongaddresslocalpartxx@x.test": "averyveryverylongaddresslocalp",
	} {
		if got := defaultUsername(in); got != want {
			t.Errorf("defaultUsername(%q) = %q, want %q", in, got, want)
		}
	}
}
