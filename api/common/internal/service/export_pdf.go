package service

import (
	"bytes"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/go-pdf/fpdf"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const cmPerInch = 2.54

// Export units: the length unit a person picked in the app.
const (
	unitCM = "cm"
	unitIN = "in"
)

// normalizeUnit reads the requested unit: inches are the app's default display unit.
func normalizeUnit(unit string) (string, error) {
	switch strings.ToLower(strings.TrimSpace(unit)) {
	case "", unitIN, "inch", "inches":
		return unitIN, nil
	case unitCM:
		return unitCM, nil
	}
	return "", invalid("unit must be cm or in")
}

// formatLength writes a stored centimetre value in unit, one decimal: "92.0 cm", "36.2 in".
func formatLength(cm float64, unit string) string {
	if unit == unitIN {
		return fmt.Sprintf("%.1f in", cm/cmPerInch)
	}
	return fmt.Sprintf("%.1f cm", cm)
}

// exportDoc is everything the measurements PDF says: what a person or a tailor needs, in the unit picked.
type exportDoc struct {
	Name     string
	Captured string
	Height   string
	Unit     string
	Rows     []email.Row
	// LessCertain says a row carries mail.LessCertainMark: its line goes under the list.
	LessCertain bool
}

func buildExportDoc(row *repository.SessionRow, values []model.Measurement, name, unit string) exportDoc {
	d := exportDoc{Name: name, Captured: row.CreatedAt.UTC().Format("2 Jan 2006"), Unit: unit}
	if row.InputHeightCM != nil {
		d.Height = formatLength(*row.InputHeightCM, unit)
	}
	for _, m := range values {
		value := formatLength(m.ValueCM, unit)
		if m.LessCertain {
			value += mail.LessCertainMark
			d.LessCertain = true
		}
		d.Rows = append(d.Rows, email.Row{Label: mail.MeasureLabel(m.Name, m.ToFloor), Value: value})
	}
	return d
}

const (
	pdfMargin  = 16.0 // mm; inside the US Letter and A4 printable areas alike
	pdfPageW   = 210.0
	pdfFooterH = 34.0
	pdfRowH    = 8.5
)

type rgb struct{ r, g, b int }

func colorOf(c string) rgb {
	v, _ := strconv.ParseUint(strings.TrimPrefix(c, "#"), 16, 32)
	return rgb{int(v >> 16 & 255), int(v >> 8 & 255), int(v & 255)}
}

// drawExportPDF draws the document in the email layout: the header band, the accent rule, the eyebrow and headline,
// a summary block, hairline rows and the brand footer, set in the brand fonts.
func drawExportPDF(d exportDoc, created time.Time) ([]byte, error) {
	brand := email.BrandTokens()
	pal := brand.Light

	pdf := fpdf.New("P", "mm", "A4", "")
	pdf.SetCompression(true)
	pdf.SetCreationDate(created)
	pdf.SetModificationDate(created)
	pdf.SetTitle("Apparule measurements", true)
	pdf.SetAuthor("Apparule by Cuesoft", true)
	pdf.SetMargins(pdfMargin, pdfMargin, pdfMargin)
	pdf.SetCellMargin(0)
	pdf.SetAutoPageBreak(true, pdfFooterH+4)
	pdf.AddUTF8FontFromBytes("jakarta", "", email.Font("PlusJakartaSans-Regular"))
	pdf.AddUTF8FontFromBytes("jakarta", "B", email.Font("PlusJakartaSans-Bold"))
	pdf.AddUTF8FontFromBytes("jakartasemi", "", email.Font("PlusJakartaSans-SemiBold"))
	pdf.AddUTF8FontFromBytes("grotesk", "B", email.Font("SpaceGrotesk-Bold"))

	text := func(c string) { v := colorOf(c); pdf.SetTextColor(v.r, v.g, v.b) }
	line := func(c string) { v := colorOf(c); pdf.SetDrawColor(v.r, v.g, v.b) }
	fill := func(c string) { v := colorOf(c); pdf.SetFillColor(v.r, v.g, v.b) }

	lang := i18n.Default
	pdf.SetFooterFunc(func() {
		pdf.SetY(-pdfFooterH)
		line(pal.Hairline)
		pdf.SetLineWidth(0.2)
		pdf.Line(pdfMargin, pdf.GetY(), pdfPageW-pdfMargin, pdf.GetY())
		pdf.SetY(pdf.GetY() + 4)
		pdf.SetFont("jakarta", "B", 7.5)
		text(pal.Text)
		pdf.CellFormat(0, 4, brand.Line, "", 1, "L", false, 0, "")
		pdf.SetFont("jakarta", "", 7)
		text(pal.Muted)
		for _, a := range brand.Addresses {
			pdf.CellFormat(0, 3.6, a, "", 1, "L", false, 0, "")
		}
		pdf.Ln(1.5)
		privacy, terms, ask := i18n.T(lang, "mail.footer.privacy"), i18n.T(lang, "mail.footer.terms"), i18n.T(lang, "mail.footer.questions")
		pdf.SetFont("jakarta", "", 7)
		plain := func(s string) { text(pal.Muted); pdf.Write(3.6, s) }
		link := func(s, href string) {
			text(pal.Link)
			x := pdf.GetX()
			pdf.WriteLinkString(3.6, s, href)
			y := pdf.GetY() + 3.1
			line(pal.Link)
			pdf.SetLineWidth(0.15)
			pdf.Line(x, y, pdf.GetX(), y)
		}
		link(privacy, brand.Privacy)
		plain(" · ")
		link(terms, brand.Terms)
		plain(" · " + ask + " ")
		link(brand.Mailbox, "mailto:"+brand.Mailbox)
		plain(".")
	})

	// Header band: the email's wordmark band, full width.
	pdf.AddPage()
	pdf.RegisterImageOptionsReader("header", fpdf.ImageOptions{ImageType: "PNG"}, bytes.NewReader(email.HeaderPNG()))
	bandH := pdfPageW * 99 / 600
	pdf.ImageOptions("header", 0, 0, pdfPageW, bandH, false, fpdf.ImageOptions{ImageType: "PNG"}, 0, "")

	y := bandH + 12
	fill(pal.Accent)
	pdf.Rect(pdfMargin, y, 21, 1, "F")
	y += 7
	pdf.SetXY(pdfMargin, y)
	pdf.SetFont("jakartasemi", "", 8)
	text(pal.Link)
	pdf.CellFormat(0, 4, "MEASUREMENTS", "", 1, "L", false, 0, "")
	pdf.SetXY(pdfMargin, y+7)
	pdf.SetFont("grotesk", "B", 24)
	text(pal.Text)
	headline := d.Name
	if headline == "" {
		headline = "Measurements"
	}
	pdf.MultiCell(pdfPageW-2*pdfMargin, 10, headline, "", "L", false)
	pdf.Ln(2)

	// Summary block in the email's label and value rows.
	rows := func(rs []email.Row) {
		for i, r := range rs {
			if i == 0 {
				line(pal.Hairline)
				pdf.SetLineWidth(0.2)
				pdf.Line(pdfMargin, pdf.GetY(), pdfPageW-pdfMargin, pdf.GetY())
			}
			if pdf.GetY()+pdfRowH > 297-pdfFooterH-4 {
				pdf.AddPage()
				pdf.SetY(pdfMargin)
				line(pal.Hairline)
				pdf.Line(pdfMargin, pdf.GetY(), pdfPageW-pdfMargin, pdf.GetY())
			}
			rowY := pdf.GetY()
			pdf.SetXY(pdfMargin, rowY)
			pdf.SetFont("jakartasemi", "", 8)
			text(pal.Muted)
			pdf.CellFormat(70, pdfRowH, strings.ToUpper(r.Label), "", 0, "L", false, 0, "")
			pdf.SetFont("jakarta", "B", 11)
			text(pal.Text)
			pdf.CellFormat(pdfPageW-2*pdfMargin-70, pdfRowH, r.Value, "", 1, "L", false, 0, "")
			line(pal.Hairline)
			pdf.Line(pdfMargin, rowY+pdfRowH, pdfPageW-pdfMargin, rowY+pdfRowH)
		}
	}
	summary := []email.Row{{Label: "Captured", Value: d.Captured}}
	if d.Height != "" {
		summary = append(summary, email.Row{Label: "Height", Value: d.Height})
	}
	summary = append(summary, email.Row{Label: "Unit", Value: map[string]string{unitCM: "Centimetres (cm)", unitIN: "Inches (in)"}[d.Unit]})
	rows(summary)

	pdf.Ln(10)
	pdf.SetFont("grotesk", "B", 14)
	text(pal.Text)
	pdf.CellFormat(0, 8, "Measurements", "", 1, "L", false, 0, "")
	pdf.Ln(2)
	rows(d.Rows)
	if d.LessCertain {
		pdf.Ln(3)
		pdf.SetFont("jakarta", "", 9)
		text(pal.Muted)
		pdf.MultiCell(pdfPageW-2*pdfMargin, 5, mail.LessCertainNote(lang), "", "L", false)
	}

	var out bytes.Buffer
	if err := pdf.Output(&out); err != nil {
		return nil, err
	}
	return out.Bytes(), nil
}
