package service_test

import (
	"context"
	"slices"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// An order used to send the picked session alone: a person who typed only a waist after two photos sent their tailor one measure
// (staging, 29 Dec 2026). It takes the newest value of each measure, a typed one before one read from photos, of its buyer alone.
func TestAnOrderSendsTheNewestValueOfEachMeasure(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "newest")
	r.in.Fabric, r.in.Colour = "Aso Oke", "Rose"
	now := time.Now().UTC().Truncate(time.Second)
	add := func(customer, method, status string, daysAgo int, source string, values map[string]float64) string {
		t.Helper()
		var id string
		at := now.AddDate(0, 0, -daysAgo)
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if err := tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, input_height_cm, created_at)
				SELECT workspace_id, id, $2, $3, 170, $4 FROM customer WHERE id = $1 RETURNING id`, customer, method, status, at).Scan(&id); err != nil {
				return err
			}
			for name, cm := range values {
				if _, err := tx.Exec(ctx, `INSERT INTO measurement (session_id, workspace_id, position, name, value_cm, source, created_at)
					SELECT id, workspace_id, 0, $2, $3, $4, $5 FROM measurement_session WHERE id = $1`, id, name, cm, source, at); err != nil {
					return err
				}
			}
			return nil
		})
		return id
	}
	var client string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `DELETE FROM measurement_session WHERE customer_id = $1`, r.customer.SelfCustomerID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = 'women' WHERE id = $1`, r.customer.SelfCustomerID); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name)
			SELECT workspace_id, 'client', 'Someone else' FROM customer WHERE id = $1 RETURNING id`, r.customer.SelfCustomerID).Scan(&client)
	})
	const photo = "mediapipe_2d_v2"
	mine := r.customer.SelfCustomerID
	oldScan := add(mine, photo, "complete", 40, "pipeline", map[string]float64{"bust": 90, "hip": 99, "knee": 37, "chest": 91})
	add(mine, "manual", "complete", 30, "pipeline", map[string]float64{"waist": 83})
	add(mine, photo, "complete", 10, "pipeline", map[string]float64{"bust": 95, "thigh": 61, "waist": 78, "hip": 94, "shoulder": 35, "gown_length": 120})
	add(mine, photo, "pending_save", 1, "pipeline", map[string]float64{"bust": 60})
	clientSet := add(client, "manual", "complete", 0, "pipeline", map[string]float64{"bust": 140, "thigh": 80})
	// Corrected today on the oldest scan: the newest word on the hip.
	if _, err := e.s.AppendCorrections(ctx, r.customer, oldScan, []service.ManualInput{{Name: "hip", ValueCM: 101}}); err != nil {
		t.Fatal(err)
	}
	add(mine, "manual", "complete", 200, "pipeline", map[string]float64{"thigh": 58, "under_bust": 80})
	add(mine, "manual", "complete", 5, "pipeline", map[string]float64{"waist": 84})

	type value struct {
		name, source string
		cm           float64
	}
	want := []value{{"bust", "pipeline", 95}, {"under_bust", "manual_correction", 80}, {"waist", "manual_correction", 84},
		{"hip", "manual_correction", 101}, {"thigh", "manual_correction", 58}, {"knee", "pipeline", 37}}
	form, err := e.s.OrderMeasurements(ctx, r.customer)
	if err != nil {
		t.Fatal(err)
	}
	var shown []value
	for _, m := range form.Measurements {
		shown = append(shown, value{m.Name, m.Source, m.ValueCM})
		// Only the thigh has a photo reading newer than its typed value.
		if (m.Photo != nil) != (m.Name == "thigh") || m.Photo != nil && m.Photo.ValueCM != 61 {
			t.Errorf("%s offers the photo reading %+v", m.Name, m.Photo)
		}
	}
	if !slices.Equal(shown, want) {
		t.Errorf("the form shows %v, want %v", shown, want)
	}
	// The photo's shoulder and gown length run between the wrong points: they are asked for, never sent.
	if len(form.Missing) != 12 || form.Missing[0] != "shoulder" || !slices.Contains(form.Missing, "gown_length") {
		t.Errorf("missing = %v, want the 12 other measures of the women's list", form.Missing)
	}

	// A client in the same workspace is another person: their set is refused.
	r.in.SessionID = clientSet
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in); code(err) != "snapshot_invalid" {
		t.Fatalf("another person's set: %v", err)
	}
	r.in.SessionID, r.in.PhotoMeasures = "", []string{"thigh", "waist"}
	want[4] = value{"thigh", "pipeline", 61}
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
	if err != nil {
		t.Fatal(err)
	}
	var sent []value
	for _, m := range order.Snapshot.Values.Measurements {
		sent = append(sent, value{m.Name, m.Source, m.ValueCM})
		if m.Name == "knee" && !m.MeasuredAt.Equal(now.AddDate(0, 0, -40)) {
			t.Errorf("the knee was read 40 days ago, the order says %s", m.MeasuredAt)
		}
	}
	if !slices.Equal(sent, want) {
		t.Errorf("the order sends %v, want %v", sent, want)
	}
	if got := order.Snapshot.Values.Method; got != photo {
		t.Errorf("an order with photo readings is named %q, want %q", got, photo)
	}

	// The order keeps what it was placed with.
	add(mine, "manual", "complete", 0, "pipeline", map[string]float64{"knee": 41})
	kept, err := e.s.Order(ctx, r.customer, order.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.EqualFunc(kept.Snapshot.Values.Measurements, order.Snapshot.Values.Measurements, func(a, b model.SnapshotValue) bool {
		return a.Name == b.Name && a.ValueCM == b.ValueCM
	}) {
		t.Errorf("a later measure changed the order: %v", kept.Snapshot.Values.Measurements)
	}
}
