package kafka

import "testing"

func TestPostTagRequestedShapes(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	post := `"post_id":"0d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6"`
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"one picture":      {`{` + post + `,"images":["a/0.jpg"],"caption":"Dress"}`, true},
		"three pictures":   {`{` + post + `,"images":["a","b","c"],"caption":""}`, true},
		"four pictures":    {`{` + post + `,"images":["a","b","c","d"],"caption":""}`, false},
		"no pictures":      {`{` + post + `,"images":[],"caption":""}`, false},
		"no caption":       {`{` + post + `,"images":["a"]}`, false},
		"a bad post id":    {`{"post_id":"x","images":["a"],"caption":""}`, false},
		"an unknown field": {`{` + post + `,"images":["a"],"caption":"","extra":1}`, false},
	}
	for name, tc := range cases {
		if err := c.Validate(EventSocialPostTagRequested, []byte(tc.body)); (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
	if TopicFor[EventSocialPostTagRequested] != TopicRequests {
		t.Error("post tagging requests ride the requests lane")
	}
}
