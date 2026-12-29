package service_test

import (
	"context"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

type sentValue struct {
	name, source string
	cm           float64
}

const (
	byPhoto  = "mediapipe_2d_v2"
	wasTyped = "manual_correction"
)

func sentValues(ms []model.SnapshotValue) (out []sentValue) {
	for _, m := range ms {
		out = append(out, sentValue{m.Name, m.Source, m.ValueCM})
	}
	return out
}

// vaultRig is an order rig whose buyer has the women's list and an empty vault; add files a set at a day of December 2026.
type vaultRig struct {
	orderRig
	add func(customer, method, status string, day int, values map[string]float64) string
}

func newVaultRig(t *testing.T, e *env, tag string) vaultRig {
	t.Helper()
	r := newOrderRig(t, e, tag)
	r.in.Fabric, r.in.Colour, r.in.SessionID = "Aso Oke", "Rose", ""
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `DELETE FROM measurement_session WHERE customer_id = $1`, r.customer.SelfCustomerID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = 'women' WHERE id = $1`, r.customer.SelfCustomerID)
		return err
	})
	return vaultRig{r, func(customer, method, status string, day int, values map[string]float64) (id string) {
		t.Helper()
		var template *string
		if method == byPhoto {
			women := "women"
			template = &women
		}
		at := time.Date(2026, 12, day, 9, 0, 0, 0, time.UTC)
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if err := tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, input_height_cm, template, created_at)
				SELECT workspace_id, id, $2, $3, 170, $4, $5 FROM customer WHERE id = $1 RETURNING id`, customer, method, status, template, at).Scan(&id); err != nil {
				return err
			}
			for name, cm := range values {
				if _, err := tx.Exec(ctx, `INSERT INTO measurement (session_id, workspace_id, position, name, value_cm, source, created_at)
					SELECT id, workspace_id, 0, $2, $3, 'pipeline', $4 FROM measurement_session WHERE id = $1`, id, name, cm, at); err != nil {
					return err
				}
			}
			return nil
		})
		return id
	}}
}

// An order used to send the picked session alone: a person who typed only a waist after two photos sent their tailor one measure
// (staging, 29 Dec 2026). It takes the newest value of each measure, a typed one before one read from photos, of its buyer alone.
func TestAnOrderSendsTheNewestValueOfEachMeasure(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newVaultRig(t, e, "newest")
	mine := r.customer.SelfCustomerID
	var client string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name)
			SELECT workspace_id, 'client', 'Someone else' FROM customer WHERE id = $1 RETURNING id`, mine).Scan(&client)
	})
	oldScan := r.add(mine, byPhoto, "complete", 1, map[string]float64{"bust": 90, "hip": 99, "knee": 37, "chest": 91})
	r.add(mine, "manual", "complete", 3, map[string]float64{"waist": 83, "bust_span": 19})
	r.add(mine, byPhoto, "complete", 10, map[string]float64{"bust": 95, "bust_span": 21, "waist": 78, "hip": 94, "shoulder": 35, "gown_length": 120})
	r.add(mine, byPhoto, "pending_save", 20, map[string]float64{"bust": 60})
	clientSet := r.add(client, "manual", "complete", 21, map[string]float64{"bust": 140, "thigh": 80})
	r.add(mine, "manual", "complete", 15, map[string]float64{"waist": 84})
	// Corrected now on the oldest scan: the newest word on the hip.
	if _, err := e.s.AppendCorrections(ctx, r.customer, oldScan, []service.ManualInput{{Name: "hip", ValueCM: 101}}); err != nil {
		t.Fatal(err)
	}

	want := []sentValue{{"bust", "pipeline", 95}, {"bust_span", wasTyped, 19}, {"waist", wasTyped, 84}, {"hip", wasTyped, 101}, {"knee", "pipeline", 37}}
	form, err := e.s.OrderMeasurements(ctx, r.customer)
	if err != nil {
		t.Fatal(err)
	}
	var shown []model.SnapshotValue
	for _, m := range form.Measurements {
		shown = append(shown, m.SnapshotValue)
		// Of the typed values only the bust span has a newer photo reading: the waist was typed later, and the hip corrected.
		if (m.Photo != nil) != (m.Name == "bust_span") || m.Photo != nil && m.Photo.ValueCM != 21 {
			t.Errorf("%s offers the photo reading %+v", m.Name, m.Photo)
		}
	}
	if got := sentValues(shown); !slices.Equal(got, want) {
		t.Errorf("the form shows %v, want %v", got, want)
	}
	// A photo reads the shoulder and the gown length too far out: they are asked for, never sent.
	if len(form.Missing) != 13 || form.Missing[0] != "shoulder" || !slices.Contains(form.Missing, "gown_length") {
		t.Errorf("missing = %v, want the 13 other measures of the women's list", form.Missing)
	}

	// A client in the same workspace is another person: their set is refused.
	r.in.SessionID = clientSet
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in); code(err) != "snapshot_invalid" {
		t.Fatalf("another person's set: %v", err)
	}
	r.in.SessionID, r.in.PhotoMeasures = "", []string{"bust_span", "hip"}
	want[1] = sentValue{"bust_span", "pipeline", 21}
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	sent := order.Snapshot.Values
	if got := sentValues(sent.Measurements); !slices.Equal(got, want) {
		t.Errorf("the order sends %v, want %v", got, want)
	}
	// The tailor is told what the order goes without, by the buyer's list of that day.
	if !slices.Equal(sent.Missing, form.Missing) {
		t.Errorf("the order names %v as missing, the form named %v", sent.Missing, form.Missing)
	}
	if knee := sent.Measurements[4]; knee.MeasuredAt.Day() != 1 {
		t.Errorf("the knee was read on the 1st, the order says %s", knee.MeasuredAt)
	}
	if sent.Method != byPhoto {
		t.Errorf("an order with photo readings is named %q, want %q", sent.Method, byPhoto)
	}

	// The order keeps what it was placed with, also when the buyer changes to another list.
	r.add(mine, "manual", "complete", 28, map[string]float64{"knee": 41, "shoulder": 40})
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = 'men' WHERE id = $1`, mine)
		return err
	})
	kept, err := e.s.Order(ctx, r.customer, order.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got := sentValues(kept.Snapshot.Values.Measurements); !slices.Equal(got, want) {
		t.Errorf("a later measure changed the order: %v", got)
	}
	if !slices.Equal(kept.Snapshot.Values.Missing, form.Missing) {
		t.Errorf("a later list changed what the order was placed without: %v", kept.Snapshot.Values.Missing)
	}
}

// The website's typed form used to open filled in with photo readings and to save them as typed: those are still photo readings, in the
// rounding of its inches, and must not reach a tailor as somebody's tape.
func TestAnOrderKnowsAPhotoReadingInATypedSet(t *testing.T) {
	e := setup(t)
	r := newVaultRig(t, e, "copied")
	mine := r.customer.SelfCustomerID
	r.add(mine, byPhoto, "complete", 1, map[string]float64{"shoulder": 38.3, "gown_length": 120, "bust": 92, "waist": 78})
	r.add(mine, "manual", "complete", 2, map[string]float64{"shoulder": 38.4, "gown_length": 120, "bust": 92.1, "waist": 83})
	r.add(mine, byPhoto, "complete", 3, map[string]float64{"bust": 94})
	order, err := e.s.CreateRequest(context.Background(), r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	want := []sentValue{{"bust", "pipeline", 94}, {"waist", wasTyped, 83}}
	if got := sentValues(order.Snapshot.Values.Measurements); !slices.Equal(got, want) {
		t.Errorf("the order sends %v, want %v", got, want)
	}
}

// The apps in the stores show the values of the set their user picks and send its id: what they showed is what goes, with the gaps filled.
func TestAnOrderKeepsThePickedSetsOwnValues(t *testing.T) {
	e := setup(t)
	r := newVaultRig(t, e, "picked")
	mine := r.customer.SelfCustomerID
	r.add(mine, "manual", "complete", 1, map[string]float64{"hip": 101, "shoulder": 44, "knee": 40})
	r.in.SessionID = r.add(mine, byPhoto, "complete", 5, map[string]float64{"hip": 95, "shoulder": 35, "bust": 90})
	order, err := e.s.CreateRequest(context.Background(), r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	want := []sentValue{{"shoulder", wasTyped, 44}, {"bust", "pipeline", 90}, {"hip", "pipeline", 95}, {"knee", wasTyped, 40}}
	if got := sentValues(order.Snapshot.Values.Measurements); !slices.Equal(got, want) {
		t.Errorf("the order sends %v, want %v", got, want)
	}
}

// The owner's own page marks what a photo reads too far out, copied into a typed set or not; a client book holds none of it. A length typed
// "to the floor" says so all the way to the tailor, one typed before does not.
func TestSetsMarkPhotoReadingsNotForATailor(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newVaultRig(t, e, "marked")
	mine := r.customer.SelfCustomerID
	r.add(mine, byPhoto, "complete", 1, map[string]float64{"shoulder": 38.3, "bust": 92})
	r.add(mine, "manual", "complete", 2, map[string]float64{"shoulder": 38.4, "waist": 83, "skirt_length": 95})
	if _, err := e.s.CreateManualSession(ctx, r.customer, []service.ManualInput{{Name: "trouser_length", ValueCM: 104, ToFloor: true}}, nil, nil, ""); err != nil {
		t.Fatal(err)
	}
	page, err := e.s.Sessions(ctx, r.customer, service.Paging{Limit: 20})
	if err != nil {
		t.Fatal(err)
	}
	var marked, floor, plain []string
	for _, set := range page.(struct {
		Items      []model.Session `json:"items"`
		NextCursor *string         `json:"next_cursor"`
	}).Items {
		for _, m := range set.Measurements {
			switch {
			case m.NotForTailor:
				marked = append(marked, set.Method+" "+m.Name)
			case m.ToFloor:
				floor = append(floor, m.Name)
			default:
				plain = append(plain, m.Name)
			}
			if m.CopyOf != nil {
				t.Errorf("%s serves where it was copied from", m.Name)
			}
		}
	}
	slices.Sort(plain)
	if !slices.Equal(marked, []string{"manual shoulder", byPhoto + " shoulder"}) || !slices.Equal(floor, []string{"trouser_length"}) ||
		!slices.Equal(plain, []string{"bust", "skirt_length", "waist"}) {
		t.Errorf("marked %v, to the floor %v, others %v", marked, floor, plain)
	}

	order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	for _, m := range order.Snapshot.Values.Measurements {
		if m.ToFloor != (m.Name == "trouser_length") {
			t.Errorf("the order says %s to the floor = %v", m.Name, m.ToFloor)
		}
	}
	// The apps in the stores show no mark: the order's first message says it.
	var opening string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT body FROM thread_message WHERE request_id = $1 ORDER BY created_at LIMIT 1`, order.ID).Scan(&opening)
	})
	if !strings.HasSuffix(opening, "are attached. My trouser length is measured to the floor, barefoot. It is not the finished length.") {
		t.Errorf("the order opens with %q", opening)
	}

	client, err := e.s.CreateClient(ctx, r.designer, service.ClientInput{Name: "Ada"})
	if err != nil {
		t.Fatal(err)
	}
	r.add(client.ID, byPhoto, "complete", 3, map[string]float64{"shoulder": 35, "hip": 99})
	book, err := e.s.Client(ctx, r.designer, client.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(book.Latest) != 1 || book.Latest[0].Name != "hip" || len(book.Sessions[0].Measurements) != 1 {
		t.Errorf("the client book holds %+v", book.Latest)
	}
	// Nobody knows how a tailor took a client's length: neither way in takes the mark.
	floorOnly := []service.ManualInput{{Name: "skirt_length", ValueCM: 100, ToFloor: true}}
	if _, err := e.s.CreateClientManual(ctx, r.designer, client.ID, floorOnly, nil, nil, ""); code(err) != "validation_failed" {
		t.Errorf("a client's set took the floor mark: %v", err)
	}
	if _, err := e.s.AppendCorrections(ctx, r.designer, book.Sessions[0].ID, floorOnly); code(err) != "validation_failed" {
		t.Errorf("a client's correction took the floor mark: %v", err)
	}
}

// A correction in a typed set is typed on purpose, also when it lands beside a photo reading: the person's page and the order agree.
func TestACorrectedTypedValueIsNoCopyOfAPhotoReading(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newVaultRig(t, e, "corrected")
	mine := r.customer.SelfCustomerID
	r.add(mine, byPhoto, "complete", 1, map[string]float64{"shoulder": 38.3})
	set := r.add(mine, "manual", "complete", 2, map[string]float64{"shoulder": 41})
	if _, err := e.s.AppendCorrections(ctx, r.customer, set, []service.ManualInput{{Name: "shoulder", ValueCM: 38.4}}); err != nil {
		t.Fatal(err)
	}
	page, err := e.s.Session(ctx, r.customer, set)
	if err != nil {
		t.Fatal(err)
	}
	if last := page.Measurements[len(page.Measurements)-1]; last.ValueCM != 38.4 || last.NotForTailor {
		t.Errorf("the page shows %+v", last)
	}
	form, err := e.s.OrderMeasurements(ctx, r.customer)
	if err != nil {
		t.Fatal(err)
	}
	if len(form.Measurements) != 1 || form.Measurements[0].ValueCM != 38.4 {
		t.Errorf("the order sends %+v", form.Measurements)
	}
}

// A waist read on the men's list went to a tailor after the buyer changed to the women's list, which refuses it (staging, 29 Dec 2026).
// Either list holds a photo reading back: on the page, the order, an export and in a client book.
func TestAPhotoReadingIsHeldByTheListOfTodayToo(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newVaultRig(t, e, "switched")
	mine := r.customer.SelfCustomerID
	change := func(sql string, args ...any) {
		t.Helper()
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, sql, args...)
			return err
		})
	}
	scannedOnMen := func(person string) string {
		id := r.add(person, byPhoto, "complete", 1, map[string]float64{"waist": 82, "hip": 100})
		change(`UPDATE measurement_session SET template = 'men' WHERE id = $1`, id)
		return id
	}
	fills := func(person, list string) {
		change(`UPDATE customer SET measurement_template = $2 WHERE id = $1`, person, list)
	}
	scan := scannedOnMen(mine)
	copied := r.add(mine, "manual", "complete", 2, map[string]float64{"waist": 82.1})

	// check reads the waist everywhere it is judged: counts is the value an order takes, 0 for none.
	check := func(when string, counts float64, held bool) {
		t.Helper()
		for _, id := range []string{scan, copied} {
			set, err := e.s.Session(ctx, r.customer, id)
			if err != nil {
				t.Fatal(err)
			}
			for _, m := range set.Measurements {
				if m.Name == "waist" && m.NotForTailor != held {
					t.Errorf("%s: the page holds the waist of a %s set back = %v", when, set.Method, m.NotForTailor)
				}
			}
		}
		form, err := e.s.OrderMeasurements(ctx, r.customer)
		if err != nil {
			t.Fatal(err)
		}
		var waist float64
		for _, m := range form.Measurements {
			if m.Name == "waist" {
				waist = m.ValueCM
				if m.Photo != nil && held {
					t.Errorf("%s: the form offers the photo's waist %v", when, m.Photo.ValueCM)
				}
			}
		}
		if waist != counts || slices.Contains(form.Missing, "waist") != (counts == 0) {
			t.Errorf("%s: an order takes the waist %v and misses %v, want %v", when, waist, form.Missing, counts)
		}
		file, err := e.s.ExportSession(ctx, r.customer, scan, "csv", "cm")
		if err != nil {
			t.Fatal(err)
		}
		if got := strings.Contains(string(e.store.objects[strings.TrimPrefix(file.URL, "https://signed.test/")]), "waist,"); got == held {
			t.Errorf("%s: the export holds the waist = %v", when, got)
		}
	}
	fills(mine, "men")
	check("on the men's list", 82, false)
	fills(mine, "women")
	check("changed to the women's list", 0, true)
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	if got := sentValues(order.Snapshot.Values.Measurements); !slices.Equal(got, []sentValue{{"hip", "pipeline", 100}}) || !slices.Contains(order.Snapshot.Values.Missing, "waist") {
		t.Errorf("the order sends %v without %v", got, order.Snapshot.Values.Missing)
	}
	fills(mine, "men")
	check("back on the men's list", 82, false)
	change(`UPDATE measurement_session SET template = 'women' WHERE id = $1`, scan)
	check("scanned on the women's list, now on the men's", 0, true)
	r.add(mine, "manual", "complete", 3, map[string]float64{"waist": 90})
	fills(mine, "women")
	check("typed", 90, true)

	client, err := e.s.CreateClient(ctx, r.designer, service.ClientInput{Name: "Ada"})
	if err != nil {
		t.Fatal(err)
	}
	scannedOnMen(client.ID)
	for list, want := range map[string]int{"men": 2, "women": 1} {
		fills(client.ID, list)
		book, err := e.s.Client(ctx, r.designer, client.ID)
		if err != nil {
			t.Fatal(err)
		}
		if len(book.Latest) != want {
			t.Errorf("the book of a client on the %s's list holds %+v", list, book.Latest)
		}
	}
}

// A photo reads a woman's shoulder to waist too far out: her page, an order, an export and a client book all hold it back, the men's list as before not.
func TestShoulderToWaistIsHeldOnTheWomensListOnly(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newVaultRig(t, e, "to-waist")
	mine := r.customer.SelfCustomerID
	values := map[string]float64{"shoulder_to_waist": 41, "hip": 100}
	scan := r.add(mine, byPhoto, "complete", 1, values)
	for _, list := range []string{"women", "men"} {
		held := list == "women"
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = $2 WHERE id = $1`, mine, list); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `UPDATE measurement_session SET template = $2 WHERE id = $1`, scan, list)
			return err
		})
		set, err := e.s.Session(ctx, r.customer, scan)
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range set.Measurements {
			if m.NotForTailor != (held && m.Name == "shoulder_to_waist") {
				t.Errorf("%s: the page holds %s back = %v", list, m.Name, m.NotForTailor)
			}
		}
		file, err := e.s.ExportSession(ctx, r.customer, scan, "csv", "cm")
		if err != nil {
			t.Fatal(err)
		}
		if got := strings.Contains(string(e.store.objects[strings.TrimPrefix(file.URL, "https://signed.test/")]), "shoulder_to_waist,"); got == held {
			t.Errorf("%s: the export holds it = %v", list, got)
		}
		if !held {
			continue
		}
		order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
		if err != nil {
			t.Fatal(err)
		}
		if got := sentValues(order.Snapshot.Values.Measurements); !slices.Equal(got, []sentValue{{"hip", "pipeline", 100}}) || !slices.Contains(order.Snapshot.Values.Missing, "shoulder_to_waist") {
			t.Errorf("the order sends %v without %v", got, order.Snapshot.Values.Missing)
		}
		client, err := e.s.CreateClient(ctx, r.designer, service.ClientInput{Name: "Ada", Template: &list})
		if err != nil {
			t.Fatal(err)
		}
		r.add(client.ID, byPhoto, "complete", 1, values)
		book, err := e.s.Client(ctx, r.designer, client.ID)
		if err != nil {
			t.Fatal(err)
		}
		if len(book.Latest) != 1 || book.Latest[0].Name != "hip" {
			t.Errorf("the client book holds %+v", book.Latest)
		}
	}
}
