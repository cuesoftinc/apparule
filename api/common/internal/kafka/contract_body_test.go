package kafka

import "testing"

func TestBodyMeshResultNamesOnlyAScratchFileAndABuildKey(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	const (
		customer = `"customer_id":"1e2f3a4b-5c6d-4e7f-8091-a2b3c4d5e6f7"`
		key      = `"key":"9f86d081884c7d659a2feaa0c55ad015-3a7bd3e2360a"`
		scratch  = `"glb_key":"apparule/stg/compute/body-0b1c2d3e-4f50-4617-8a9b-0c1d2e3f4a5b.glb"`
	)
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"a scratch file":       {"{" + customer + "," + key + `,"status":"ready",` + scratch + "}", true},
		"another folder":       {"{" + customer + "," + key + `,"status":"ready","glb_key":"apparule/stg/bodies/x/y.glb"}`, false},
		"a path out of it":     {"{" + customer + "," + key + `,"status":"ready","glb_key":"apparule/stg/compute/../bodies/x.glb"}`, false},
		"a name that is no id": {"{" + customer + "," + key + `,"status":"ready","glb_key":"apparule/stg/compute/body-x.glb"}`, false},
		"a key with a slash":   {"{" + customer + `,"key":"a/b","status":"ready",` + scratch + "}", false},
		"ready with no file":   {"{" + customer + "," + key + `,"status":"ready"}`, false},
	}
	for name, tc := range cases {
		if err := c.Validate(EventBodyMeshResult, []byte(tc.body)); (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
}
