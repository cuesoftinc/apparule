package kafka

import "testing"

const (
	jobID    = "3c4d5e6f-7a8b-4c9d-8e0f-1a2b3c4d5e6f"
	postID   = "0d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6"
	sketchID = "5e6f7a8b-9cad-4ebf-8021-3c4d5e6f7a8b"
)

func TestGarmentRequestedShapes(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	head := `"job_id":"` + jobID + `","wearer_hint":null,"title":"Dress",`
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"a post":                   {head + `"post_id":"` + postID + `","sketch_id":null,"source":"post","images":["a/0.jpg"]}`, true},
		"a sketch":                 {head + `"post_id":null,"sketch_id":"` + sketchID + `","source":"sketch","images":["a/s.jpg"]}`, true},
		"four pictures":            {head + `"post_id":"` + postID + `","sketch_id":null,"source":"post","images":["a","b","c","d"]}`, true},
		"five pictures":            {head + `"post_id":"` + postID + `","sketch_id":null,"source":"post","images":["a","b","c","d","e"]}`, false},
		"no pictures":              {head + `"post_id":"` + postID + `","sketch_id":null,"source":"post","images":[]}`, false},
		"a post source with no id": {head + `"post_id":null,"sketch_id":null,"source":"post","images":["a"]}`, false},
		"both ids":                 {head + `"post_id":"` + postID + `","sketch_id":"` + sketchID + `","source":"post","images":["a"]}`, false},
		"a sketch source, post id": {head + `"post_id":"` + postID + `","sketch_id":null,"source":"sketch","images":["a"]}`, false},
		"a bad wearer hint":        {`"job_id":"` + jobID + `","wearer_hint":"child","title":"x","post_id":"` + postID + `","sketch_id":null,"source":"post","images":["a"]}`, false},
		"an unknown field":         {head + `"post_id":"` + postID + `","sketch_id":null,"source":"post","images":["a"],"extra":1}`, false},
	}
	for name, tc := range cases {
		err := c.Validate(EventTryOnGarmentRequested, []byte("{"+tc.body))
		if (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
}

func TestGarmentResultShapes(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	ready := `"status":"ready","glb_key":"a/g.glb","preview_key":"a/p.jpg","wearer":"male","base_colour":"#0a1B2c"`
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"ready for a post":     {`"job_id":"` + jobID + `","post_id":"` + postID + `",` + ready, true},
		"ready for a sketch":   {`"job_id":"` + jobID + `","post_id":null,"sketch_id":"` + sketchID + `",` + ready, true},
		"failed with a reason": {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"failed","glb_key":null,"preview_key":null,"design_key":null,"wearer":null,"base_colour":null,"reason":"no garment"`, true},
		"failed, nothing else": {`"job_id":"` + jobID + `","sketch_id":"` + sketchID + `","status":"failed"`, true},
		"ready, no model":      {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"ready","preview_key":"a/p.jpg","wearer":"male"`, false},
		"ready, null model":    {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"ready","glb_key":null,"preview_key":"a/p.jpg","wearer":"male"`, false},
		"ready, no wearer":     {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"ready","glb_key":"a/g.glb","preview_key":"a/p.jpg"`, false},
		"no post or sketch":    {`"job_id":"` + jobID + `",` + ready, false},
		"a bad colour":         {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"ready","glb_key":"a","preview_key":"b","wearer":"male","base_colour":"blue"`, false},
		"a bad status":         {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"done"`, false},
		"an unknown field":     {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"failed","extra":1`, false},
	}
	for name, tc := range cases {
		err := c.Validate(EventTryOnGarmentResult, []byte("{"+tc.body+"}"))
		if (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
}

func TestGarmentEventsRideTheSharedLanes(t *testing.T) {
	if TopicFor[EventTryOnGarmentRequested] != TopicRequests || TopicFor[EventTryOnGarmentResult] != TopicResults {
		t.Fatalf("lanes: %q, %q", TopicFor[EventTryOnGarmentRequested], TopicFor[EventTryOnGarmentResult])
	}
}
