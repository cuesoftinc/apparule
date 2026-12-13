package kafka

import (
	"strings"
	"testing"
)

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

func TestRenderRequestedShapes(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	account := `"account_id":"` + sketchID + `"`
	head := `"job_id":"` + jobID + `",` + account + `,"wearer":"female",`
	garment := `"post_id":"` + postID + `","garment_image_key":"a/0.jpg","garment_glb_key":"a/g.glb","fabric_id":"ankara","colour_id":"indigo","colour_hex":"#8E9AB5",`
	bare := `"post_id":"` + postID + `","garment_image_key":"a/0.jpg","garment_glb_key":null,"fabric_id":null,"colour_id":null,"colour_hex":null,`
	photo := `"person":{"kind":"photo","key":"a/front.jpg"},`
	body := `"person":{"kind":"body","key":"abc123"},`
	look := `"look":{"sex":"female","hair":"bob","hair_colour":"black","skin_tone":"deep"}`
	measures := `"measures":{"height":168,"bust":92,"waist":74,"hips":100},` + look
	portrait := `"purpose":"portrait","post_id":null,"garment_image_key":null,"garment_glb_key":null,"fabric_id":null,"colour_id":null,"colour_hex":null,"measures":null,"look":null,`
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"a photo try-on":              {head + `"purpose":"try_on",` + garment + photo + `"measures":null,"look":null`, true},
		"a photo try-on, nothing set": {head + `"purpose":"try_on",` + bare + photo + `"measures":null,"look":null`, true},
		"a body try-on":               {head + `"purpose":"try_on",` + garment + body + measures, true},
		"a body with no measures":     {head + `"purpose":"try_on",` + garment + body + `"measures":null,` + look, false},
		"a body with no look":         {head + `"purpose":"try_on",` + garment + body + `"measures":{"height":168,"bust":92,"waist":74,"hips":100},"look":null`, false},
		"a body with a half look":     {head + `"purpose":"try_on",` + garment + body + `"measures":{"height":168,"bust":92,"waist":74,"hips":100},"look":{"sex":"female","hair":"bob"}`, false},
		"a body look of a child":      {head + `"purpose":"try_on",` + garment + body + `"measures":{"height":168,"bust":92,"waist":74,"hips":100},"look":{"sex":"child","hair":"bob","hair_colour":"black","skin_tone":"deep"}`, false},
		"a photo with a look":         {head + `"purpose":"try_on",` + garment + photo + `"measures":null,` + look, false},
		"a portrait with a look":      {head + strings.Replace(portrait, `"look":null`, look, 1) + photo[:len(photo)-1], false},
		"a photo with measures":       {head + `"purpose":"try_on",` + garment + photo + measures, false},
		"a body with a missing hip":   {head + `"purpose":"try_on",` + garment + body + `"measures":{"height":168,"bust":92,"waist":74}`, false},
		"a try-on with no post":       {head + `"purpose":"try_on","post_id":null,"garment_image_key":"a/0.jpg","garment_glb_key":null,"fabric_id":null,"colour_id":null,"colour_hex":null,` + photo + `"measures":null,"look":null`, false},
		"a try-on with no picture":    {head + `"purpose":"try_on","post_id":"` + postID + `","garment_image_key":null,"garment_glb_key":null,"fabric_id":null,"colour_id":null,"colour_hex":null,` + photo + `"measures":null,"look":null`, false},
		"a bad colour":                {head + `"purpose":"try_on",` + strings.Replace(garment, "#8E9AB5", "blue", 1) + photo + `"measures":null,"look":null`, false},
		"a bad wearer":                {`"job_id":"` + jobID + `",` + account + `,"wearer":"child","purpose":"try_on",` + garment + photo + `"measures":null,"look":null`, false},
		"a portrait":                  {head + portrait + photo[:len(photo)-1], true},
		"a portrait of the body":      {head + portrait + body[:len(body)-1], false},
		"a portrait naming a post":    {head + strings.Replace(portrait, `"post_id":null`, `"post_id":"`+postID+`"`, 1) + photo[:len(photo)-1], false},
		"a portrait with a garment":   {head + strings.Replace(portrait, `"garment_image_key":null`, `"garment_image_key":"a/0.jpg"`, 1) + photo[:len(photo)-1], false},
		"no purpose":                  {head + garment + photo + `"measures":null,"look":null`, false},
		"an unknown purpose":          {head + `"purpose":"selfie",` + garment + photo + `"measures":null,"look":null`, false},
		"an unknown field":            {head + `"purpose":"try_on",` + garment + photo + `"measures":null,"look":null,"extra":1`, false},
	}
	for name, tc := range cases {
		err := c.Validate(EventTryOnRenderRequested, []byte("{"+tc.body+"}"))
		if (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
}

func TestRenderResultShapes(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	ids := `"job_id":"` + jobID + `","post_id":"` + postID + `","account_id":"` + sketchID + `",`
	cases := map[string]struct {
		body string
		ok   bool
	}{
		"ready":                {ids + `"status":"ready","image_key":"a/r.jpg","reason":null`, true},
		"ready for a portrait": {`"job_id":"` + jobID + `","post_id":null,"account_id":"` + sketchID + `","status":"ready","image_key":"a/r.jpg"`, true},
		"ready, no post key":   {`"job_id":"` + jobID + `","account_id":"` + sketchID + `","status":"ready","image_key":"a/r.jpg"`, true},
		"failed with a reason": {ids + `"status":"failed","image_key":null,"reason":"no_person_found"`, true},
		"failed, nothing else": {ids + `"status":"failed"`, true},
		"ready, no picture":    {ids + `"status":"ready"`, false},
		"ready, null picture":  {ids + `"status":"ready","image_key":null`, false},
		"no account":           {`"job_id":"` + jobID + `","post_id":"` + postID + `","status":"failed"`, false},
		"a bad status":         {ids + `"status":"done"`, false},
		"an unknown field":     {ids + `"status":"failed","extra":1`, false},
		"a reason too long":    {ids + `"status":"failed","reason":"` + strings.Repeat("x", 201) + `"`, false},
	}
	for name, tc := range cases {
		err := c.Validate(EventTryOnRenderResult, []byte("{"+tc.body+"}"))
		if (err == nil) != tc.ok {
			t.Errorf("%s: valid = %v, want %v (%v)", name, err == nil, tc.ok, err)
		}
	}
}

func TestRenderEventsRideTheSharedLanes(t *testing.T) {
	if TopicFor[EventTryOnRenderRequested] != TopicRequests || TopicFor[EventTryOnRenderResult] != TopicResults {
		t.Fatalf("lanes: %q, %q", TopicFor[EventTryOnRenderRequested], TopicFor[EventTryOnRenderResult])
	}
}
