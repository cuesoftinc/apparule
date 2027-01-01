package service

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func exportRow() *repository.SessionRow {
	conf, h := 0.93, 172.7
	return &repository.SessionRow{Session: model.Session{
		ID: "sess-1", Method: "photo_scan", InputHeightCM: &h, CreatedAt: time.Date(2026, 12, 12, 9, 0, 0, 0, time.UTC),
		Measurements: []model.Measurement{
			{Name: "shoulder_width", ValueCM: 42.5, Source: "ai", Confidence: &conf},
			{Name: "waist", ValueCM: 76, Source: "manual_correction"},
			{Name: "trouser_length", ValueCM: 104, Source: "manual_correction", ToFloor: true},
			{Name: "thigh", ValueCM: 44, Source: "pipeline"},
		},
	}}
}

func TestExportDocFollowsTheUnitPicked(t *testing.T) {
	in := buildExportDoc(exportRow(), fileValues(exportRow(), nil), "Kiki Adeyemi", unitIN)
	if in.Height != "68.0 in" || in.Rows[0].Value != "16.7 in" || in.Rows[1].Value != "29.9 in" || in.Rows[0].Label != "Shoulder width" {
		t.Fatalf("inches: %+v", in)
	}
	cm := buildExportDoc(exportRow(), fileValues(exportRow(), nil), "Kiki Adeyemi", unitCM)
	if cm.Height != "172.7 cm" || cm.Rows[0].Value != "42.5 cm" || cm.Rows[1].Value != "76.0 cm" {
		t.Fatalf("centimetres: %+v", cm)
	}
	// A length taken to the floor says so; a photo reads the thigh less well, so it carries the mark and the list its line.
	if len(cm.Rows) != 4 || cm.Rows[2].Label != "Trouser length, to the floor" || cm.Rows[3].Value != "44.0 cm *" || !cm.LessCertain {
		t.Fatalf("rows: %+v", cm.Rows)
	}
	for _, r := range append(cm.Rows, in.Rows...) {
		if strings.Contains(r.Value, "cm") == strings.Contains(r.Value, " in") {
			t.Fatalf("mixed units in %q", r.Value)
		}
	}
	for in, want := range map[string]string{"": unitIN, "IN": unitIN, "cm": unitCM} {
		if got, err := normalizeUnit(in); err != nil || got != want {
			t.Fatalf("normalizeUnit(%q) = %q, %v", in, got, err)
		}
	}
	if _, err := normalizeUnit("yards"); err == nil {
		t.Fatal("an unknown unit must be refused")
	}
}

func TestExportDocCarriesNoTechnicalFields(t *testing.T) {
	raw, err := json.Marshal(buildExportDoc(exportRow(), fileValues(exportRow(), nil), "Kiki Adeyemi", unitCM))
	if err != nil {
		t.Fatal(err)
	}
	for _, banned := range []string{"onfidence", "photo_scan", "sess-1", "manual", "method", "source"} {
		if strings.Contains(string(raw), banned) {
			t.Fatalf("export doc carries %q: %s", banned, raw)
		}
	}
}

func TestExportPDFIsBrandedAndEmbedsTheBrandFonts(t *testing.T) {
	data, ctype, err := renderExport(exportRow(), fileValues(exportRow(), nil), "pdf", "Kiki Adeyemi", unitIN)
	if err != nil || ctype != "application/pdf" || !bytes.HasPrefix(data, []byte("%PDF-")) {
		t.Fatalf("pdf: %v %s", err, ctype)
	}
	if n := bytes.Count(data, []byte("/FontFile2")); n < 3 {
		t.Fatalf("brand fonts embedded: %d", n)
	}
	if bytes.Contains(data, []byte("Helvetica")) || !bytes.Contains(data, []byte("/Subtype /Image")) {
		t.Fatal("the PDF must use the brand fonts and carry the header image")
	}
}

// A tailor cuts from this file: what the person typed stands in it once, for a value corrected in the set and for one typed in another.
func TestTheFileHoldsWhatThePersonTyped(t *testing.T) {
	women, h := "women", 164.3
	conf := 0.9
	set := func(method string, ms ...model.Measurement) *repository.SessionRow {
		return &repository.SessionRow{Template: &women, ListNow: &women, Session: model.Session{Method: method, Status: "complete", InputHeightCM: &h, Measurements: ms}}
	}
	photos := set("mediapipe_2d_v3",
		model.Measurement{Name: "shoulder", ValueCM: 38.5, Source: "pipeline", Confidence: &conf},
		model.Measurement{Name: "trouser_length", ValueCM: 105.7, Source: "pipeline", Confidence: &conf},
		model.Measurement{Name: "thigh", ValueCM: 58.2, Source: "pipeline", Confidence: &conf},
		model.Measurement{Name: "bust", ValueCM: 87.2, Source: "pipeline", Confidence: &conf},
		model.Measurement{Name: "trouser_length", ValueCM: 104.5, Source: "manual_correction", ToFloor: true})
	newer := set("manual", model.Measurement{Name: "shoulder", ValueCM: 41, Source: "pipeline"})
	older := set("manual", model.Measurement{Name: "shoulder", ValueCM: 40, Source: "pipeline"}, model.Measurement{Name: "bust", ValueCM: 90, Source: "pipeline"})
	unsaved := set("manual", model.Measurement{Name: "thigh", ValueCM: 50, Source: "pipeline"})
	unsaved.Status = "pending_save"
	file, _, err := renderExport(photos, fileValues(photos, []*repository.SessionRow{unsaved, newer, photos, older}), "csv", "Kiki", unitCM)
	if err != nil {
		t.Fatal(err)
	}
	want := "name,value_cm,source,confidence,measured_to,less_certain\n" +
		"shoulder,41,manual_correction,,,\n" +
		"trouser_length,104.5,manual_correction,,floor,\n" +
		"thigh,58.2,pipeline,0.69,,yes\n" +
		"bust,87.2,pipeline,0.9,,\n"
	if string(file) != want {
		t.Fatalf("got\n%s\nwant\n%s", file, want)
	}
	// An older typed set is its own record: a newer typed value doesn't rewrite it.
	if got := fileValues(older, []*repository.SessionRow{newer, photos, older}); got[0].ValueCM != 40 || got[1].ValueCM != 90 {
		t.Fatalf("the older typed set's file holds %+v", got)
	}
}
