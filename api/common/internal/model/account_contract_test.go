package model

import (
	"os"
	"reflect"
	"regexp"
	"sort"
	"strings"
	"testing"
)

// Account fields the API returns but the OpenAPI document leaves out. A new
// Account field must be documented or named here on purpose.
var accountUndocumented = map[string]bool{
	"google_sub":           true,
	"display_name":         true,
	"avatar_url":           true,
	"profile_location":     true,
	"deletion_state":       true,
	"is_staff":             true,
	"measurement_template": true,
	"notification_prefs":   true,
	"privacy_prefs":        true,
	"created_at":           true,
}

// accountSchema returns the property lines of components.schemas.Account in
// docs/api/openapi.yaml, keyed by property name.
func accountSchema(t *testing.T) map[string]string {
	t.Helper()
	raw, err := os.ReadFile("../../../../docs/api/openapi.yaml")
	if err != nil {
		t.Fatalf("read openapi.yaml: %v", err)
	}
	props := map[string]string{}
	inAccount, inProps := false, false
	key := regexp.MustCompile(`^( +)([A-Za-z_]+):`)
	for _, line := range strings.Split(string(raw), "\n") {
		m := key.FindStringSubmatch(line)
		switch {
		case m != nil && len(m[1]) == 4:
			inAccount = m[2] == "Account"
			inProps = false
		case inAccount && m != nil && len(m[1]) == 6:
			inProps = m[2] == "properties"
		case inAccount && inProps && m != nil && len(m[1]) == 8:
			props[m[2]] = line
		}
	}
	if len(props) == 0 {
		t.Fatal("read zero Account properties from openapi.yaml")
	}
	return props
}

func accountJSONFields() []string {
	var out []string
	typ := reflect.TypeOf(Account{})
	for i := 0; i < typ.NumField(); i++ {
		if name, _, _ := strings.Cut(typ.Field(i).Tag.Get("json"), ","); name != "" && name != "-" {
			out = append(out, name)
		}
	}
	return out
}

func TestAccountSchemaMatchesModel(t *testing.T) {
	doc := accountSchema(t)
	model := map[string]bool{}
	for _, f := range accountJSONFields() {
		model[f] = true
		if _, ok := doc[f]; !ok && !accountUndocumented[f] {
			t.Errorf("Account.%s is returned by the API but missing from docs/api/openapi.yaml", f)
		}
	}
	for f := range doc {
		if !model[f] {
			t.Errorf("docs/api/openapi.yaml lists Account.%s, which the Go model does not return", f)
		}
	}
	for f := range accountUndocumented {
		if _, ok := doc[f]; ok {
			t.Errorf("Account.%s is documented, remove it from accountUndocumented", f)
		}
		if !model[f] {
			t.Errorf("accountUndocumented names %s, which the Go model does not return", f)
		}
	}
}

func TestAccountSignInMethodEnumMatchesModel(t *testing.T) {
	line, ok := accountSchema(t)["sign_in_method"]
	if !ok {
		t.Fatal("sign_in_method is missing from the Account schema in docs/api/openapi.yaml")
	}
	m := regexp.MustCompile(`enum:\s*\[([^\]]*)\]`).FindStringSubmatch(line)
	if m == nil {
		t.Fatalf("sign_in_method has no enum: %s", line)
	}
	var got []string
	for _, v := range strings.Split(m[1], ",") {
		got = append(got, strings.TrimSpace(v))
	}
	want := []string{SignInGoogle, SignInApple, SignInEmail}
	sort.Strings(got)
	sort.Strings(want)
	if !reflect.DeepEqual(got, want) {
		t.Errorf("sign_in_method enum = %v, model constants = %v", got, want)
	}
}
