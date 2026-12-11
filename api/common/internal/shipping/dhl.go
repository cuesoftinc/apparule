package shipping

import (
	"context"
	"encoding/base64"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
)

// DHL is DHL Express through the MyDHL API (REST): rates, shipment creation
// with the label and customs invoice, and tracking.
//
// UNVERIFIED: written from DHL's published MyDHL API shape and tested only
// against hand-written fixtures. DHL's developer site refused automated reads,
// so no field here was checked against the live reference or a sandbox. Every
// name, code and unit is to be confirmed with credentials before it ships.
//
// MyDHL has no tracking push: ParseWebhook always refuses, and the poll job
// (shipping_poll) is how tracking reaches the order.
type DHL struct {
	cfg    Config
	client *http.Client
	Now    func() time.Time
}

const (
	dhlProduction = "https://express.api.dhl.com/mydhlapi"
	// dhlInsurance is MyDHL's value added service code for shipment insurance.
	dhlInsurance = "II"
)

func NewDHL(c Config, client *http.Client) *DHL {
	if c.BaseURL == "" {
		c.BaseURL = dhlProduction
	}
	return &DHL{cfg: c, client: client, Now: time.Now}
}

func (*DHL) Name() string     { return "dhl" }
func (*DHL) Unverified() bool { return true }

func (d *DHL) headers() map[string]string {
	token := base64.StdEncoding.EncodeToString([]byte(d.cfg.APIKey + ":" + d.cfg.APISecret))
	return map[string]string{"Authorization": "Basic " + token}
}

// major turns minor units into the decimal MyDHL takes.
func major(minor int64, cur string) float64 {
	return float64(minor) / pow10(currency.Exponent(cur))
}

// minor turns MyDHL's decimal into minor units, rounding half up.
func minor(amount float64, cur string) int64 {
	v := amount * pow10(currency.Exponent(cur))
	if v < 0 {
		return -int64(-v + 0.5)
	}
	return int64(v + 0.5)
}

func pow10(n int) float64 {
	p := 1.0
	for ; n > 0; n-- {
		p *= 10
	}
	return p
}

func dhlWhen(t time.Time) string { return t.UTC().Format("2006-01-02T15:04:05") + " GMT+00:00" }

type dhlParty struct {
	PostalCode  string `json:"postalCode,omitempty"`
	CityName    string `json:"cityName"`
	CountryCode string `json:"countryCode"`
}

type dhlPackage struct {
	Weight     float64 `json:"weight"`
	Dimensions struct {
		Length int `json:"length"`
		Width  int `json:"width"`
		Height int `json:"height"`
	} `json:"dimensions"`
}

func dhlPackageOf(p Parcel) dhlPackage {
	out := dhlPackage{Weight: float64(p.WeightG) / 1000}
	out.Dimensions.Length, out.Dimensions.Width, out.Dimensions.Height = p.LengthCM, p.WidthCM, p.HeightCM
	return out
}

type dhlMoney struct {
	TypeCode string  `json:"typeCode,omitempty"`
	Value    float64 `json:"value"`
	Currency string  `json:"currency"`
}

type dhlVAS struct {
	ServiceCode string  `json:"serviceCode"`
	Value       float64 `json:"value"`
	Currency    string  `json:"currency"`
}

type dhlRatesResponse struct {
	Products []struct {
		ProductName  string `json:"productName"`
		ProductCode  string `json:"productCode"`
		TotalPrice   []dhlPrice
		Breakdown    []dhlBreakdown `json:"detailedPriceBreakdown"`
		Capabilities struct {
			TotalTransitDays string `json:"totalTransitDays"`
		} `json:"deliveryCapabilities"`
	} `json:"products"`
}

type dhlPrice struct {
	CurrencyType  string  `json:"currencyType"`
	PriceCurrency string  `json:"priceCurrency"`
	Price         float64 `json:"price"`
}

type dhlBreakdown struct {
	CurrencyType  string `json:"currencyType"`
	PriceCurrency string `json:"priceCurrency"`
	Breakdown     []struct {
		Name        string  `json:"name"`
		ServiceCode string  `json:"serviceCode"`
		Price       float64 `json:"price"`
	} `json:"breakdown"`
}

// billing is the price in the account's billing currency, the one DHL invoices.
func billing(prices []dhlPrice) (dhlPrice, bool) {
	for _, p := range prices {
		if p.CurrencyType == "BILLC" {
			return p, true
		}
	}
	return dhlPrice{}, false
}

func (d *DHL) Quote(ctx context.Context, q QuoteRequest) ([]Rate, error) {
	if q.Parcel.WeightG <= 0 || q.From.Country == "" || q.To.Country == "" {
		return nil, ErrNoRates
	}
	body := map[string]any{
		"customerDetails": map[string]any{
			"shipperDetails":  dhlParty{PostalCode: q.From.PostalCode, CityName: q.From.City, CountryCode: q.From.Country},
			"receiverDetails": dhlParty{PostalCode: q.To.PostalCode, CityName: q.To.City, CountryCode: q.To.Country},
		},
		"accounts":                   []map[string]string{{"typeCode": "shipper", "number": d.cfg.AccountNumber}},
		"plannedShippingDateAndTime": dhlWhen(d.Now().Add(24 * time.Hour)),
		"unitOfMeasurement":          "metric",
		"isCustomsDeclarable":        q.International,
		"monetaryAmount":             []dhlMoney{{TypeCode: "declaredValue", Value: major(q.InsuredCents, q.Currency), Currency: q.Currency}},
		"packages":                   []dhlPackage{dhlPackageOf(q.Parcel)},
		"valueAddedServices":         []dhlVAS{{ServiceCode: dhlInsurance, Value: major(q.InsuredCents, q.Currency), Currency: q.Currency}},
	}
	var res dhlRatesResponse
	if err := doJSON(ctx, d.client, http.MethodPost, d.cfg.BaseURL+"/rates", d.headers(), body, &res); err != nil {
		if e, ok := err.(*apiError); ok && (e.Status == http.StatusNotFound || e.Status == http.StatusUnprocessableEntity || e.Status == http.StatusBadRequest) {
			return nil, fmt.Errorf("%w: %s", ErrNoRates, e.Body)
		}
		return nil, err
	}
	var out []Rate
	expires := d.Now().Add(24 * time.Hour)
	for _, p := range res.Products {
		total, ok := billing(p.TotalPrice)
		if !ok || total.PriceCurrency != q.Currency {
			continue // a price in another currency is not one the shopper can be charged
		}
		var insurance float64
		var hasInsurance bool
		for _, b := range p.Breakdown {
			if b.CurrencyType != "BILLC" {
				continue
			}
			for _, line := range b.Breakdown {
				if line.ServiceCode == dhlInsurance || strings.Contains(strings.ToUpper(line.Name), "INSURANCE") {
					insurance, hasInsurance = insurance+line.Price, true
				}
			}
		}
		rate := Rate{
			ID: "dhl:" + p.ProductCode, Carrier: "dhl", Service: p.ProductName, Currency: q.Currency,
			AmountCents:    minor(total.Price-insurance, q.Currency),
			InsuranceCents: minor(insurance, q.Currency),
			ExpiresAt:      expires,
		}
		if hasInsurance {
			rate.InsuredCents = q.InsuredCents // only a priced insurance line counts as cover
		}
		if days, err := strconv.Atoi(strings.TrimSpace(p.Capabilities.TotalTransitDays)); err == nil {
			rate.EtaMinDays, rate.EtaMaxDays = max(1, days-1), days
		}
		out = append(out, rate)
	}
	if len(out) == 0 {
		return nil, ErrNoRates
	}
	return out, nil
}

type dhlShipmentResponse struct {
	ShipmentTrackingNumber string `json:"shipmentTrackingNumber"`
	TrackingURL            string `json:"trackingUrl"`
	Documents              []struct {
		TypeCode    string `json:"typeCode"`
		ImageFormat string `json:"imageFormat"`
		Content     string `json:"content"`
	} `json:"documents"`
	ShipmentCharges []struct {
		CurrencyType  string  `json:"currencyType"`
		PriceCurrency string  `json:"priceCurrency"`
		Price         float64 `json:"price"`
	} `json:"shipmentCharges"`
}

func dhlAddress(a Address) map[string]any {
	lines := []string{a.Line1}
	if a.Line2 != nil && *a.Line2 != "" {
		lines = append(lines, *a.Line2)
	}
	addr := map[string]any{"postalCode": a.PostalCode, "cityName": a.City, "countryCode": a.Country, "provinceCode": a.State, "addressLine1": lines[0]}
	if len(lines) > 1 {
		addr["addressLine2"] = lines[1]
	}
	contact := map[string]string{"phone": a.Phone, "companyName": a.Name, "fullName": a.Name}
	if a.Email != "" {
		contact["email"] = a.Email
	}
	return map[string]any{"postalAddress": addr, "contactInformation": contact}
}

// BuyLabel creates the shipment: the label, the commercial invoice and the
// insurance at the declared value, for the product the rate was quoted for.
func (d *DHL) BuyLabel(ctx context.Context, l LabelRequest) (Label, error) {
	product := strings.TrimPrefix(l.Rate.ID, "dhl:")
	cur := l.Rate.Currency
	var lines []map[string]any
	var declared int64
	for i, it := range l.Customs {
		declared += it.DeclaredCents * int64(it.Quantity)
		lines = append(lines, map[string]any{
			"number": i + 1, "description": it.Description, "price": major(it.DeclaredCents, cur),
			"quantity":            map[string]any{"value": it.Quantity, "unitOfMeasurement": "PCS"},
			"commodityCodes":      []map[string]string{{"typeCode": "outbound", "value": it.HSCode}},
			"exportReasonType":    "permanent",
			"manufacturerCountry": it.OriginCountry,
			"weight":              map[string]float64{"netValue": float64(l.Parcel.WeightG) / 1000, "grossValue": float64(l.Parcel.WeightG) / 1000},
		})
	}
	if declared == 0 {
		declared = l.Rate.InsuredCents
	}
	content := map[string]any{
		"packages":              []dhlPackage{dhlPackageOf(l.Parcel)},
		"isCustomsDeclarable":   l.International,
		"declaredValue":         major(declared, cur),
		"declaredValueCurrency": cur,
		"description":           "Made to measure garment",
		"unitOfMeasurement":     "metric",
	}
	if l.International {
		content["exportDeclaration"] = map[string]any{
			"lineItems": lines,
			"invoice":   map[string]string{"number": l.Reference, "date": d.Now().UTC().Format("2006-01-02")},
		}
	}
	body := map[string]any{
		"plannedShippingDateAndTime": dhlWhen(d.Now().Add(2 * time.Hour)),
		"pickup":                     map[string]bool{"isRequested": false},
		"productCode":                product,
		"accounts":                   []map[string]string{{"typeCode": "shipper", "number": d.cfg.AccountNumber}},
		"customerReferences":         []map[string]string{{"typeCode": "CU", "value": l.Reference}},
		"customerDetails":            map[string]any{"shipperDetails": dhlAddress(l.From), "receiverDetails": dhlAddress(l.To)},
		"content":                    content,
		"valueAddedServices":         []dhlVAS{{ServiceCode: dhlInsurance, Value: major(l.Rate.InsuredCents, cur), Currency: cur}},
		"outputImageProperties": map[string]any{
			"encodingFormat": "pdf",
			"imageOptions": []map[string]any{
				{"typeCode": "label", "templateName": "ECOM26_84_001"},
				{"typeCode": "invoice", "templateName": "COMMERCIAL_INVOICE_P_10", "isRequested": l.International},
			},
		},
	}
	var res dhlShipmentResponse
	if err := doJSON(ctx, d.client, http.MethodPost, d.cfg.BaseURL+"/shipments", d.headers(), body, &res); err != nil {
		return Label{}, err
	}
	if res.ShipmentTrackingNumber == "" {
		return Label{}, fmt.Errorf("%w: DHL answered with no tracking number", ErrUnavailable)
	}
	label := Label{Carrier: "dhl", CarrierRef: res.ShipmentTrackingNumber, TrackingNumber: res.ShipmentTrackingNumber, TrackingURL: res.TrackingURL, CostCents: l.Rate.Total()}
	// DHL answers with the documents themselves, base64: they are kept as data URLs and stored by the service.
	for _, doc := range res.Documents {
		switch {
		case doc.TypeCode == "label" && doc.Content != "":
			label.LabelURL, label.LabelFormat = "data:application/pdf;base64,"+doc.Content, "PDF"
		case doc.TypeCode == "invoice" && doc.Content != "":
			label.InvoiceURL = "data:application/pdf;base64," + doc.Content
		}
	}
	// What DHL charged, when it says: the difference from the rate is booked as variance.
	for _, c := range res.ShipmentCharges {
		if c.CurrencyType == "BILLC" && c.PriceCurrency == cur {
			label.CostCents = minor(c.Price, cur)
		}
	}
	return label, nil
}

type dhlTrackingResponse struct {
	Shipments []struct {
		Events []struct {
			Date        string `json:"date"`
			Time        string `json:"time"`
			TypeCode    string `json:"typeCode"`
			Description string `json:"description"`
			ServiceArea []struct {
				Description string `json:"description"`
			} `json:"serviceArea"`
		} `json:"events"`
	} `json:"shipments"`
}

// dhlStatus maps a MyDHL event type code onto ours. OK is delivery; WC is with
// the delivery courier; the refusals and holds are problems; RT is on its way back.
func dhlStatus(code string) string {
	switch code {
	case "OK":
		return StatusDelivered
	case "WC":
		return StatusOutForDelivery
	case "RD", "UD", "NH", "MC", "HI", "OH", "CA", "BA":
		return StatusException
	case "RT", "RR":
		return StatusReturned
	}
	return StatusInTransit
}

func (d *DHL) Track(ctx context.Context, tracking, _ string) ([]Event, error) {
	q := url.Values{"shipmentTrackingNumber": {tracking}, "trackingView": {"all-checkpoints"}, "levelOfDetail": {"all"}}
	var res dhlTrackingResponse
	if err := doJSON(ctx, d.client, http.MethodGet, d.cfg.BaseURL+"/tracking?"+q.Encode(), d.headers(), nil, &res); err != nil {
		return nil, err
	}
	var out []Event
	for _, s := range res.Shipments {
		for _, e := range s.Events {
			// DHL dates events in the local time of the service area; they are read as UTC.
			at, err := time.Parse("2006-01-02 15:04:05", e.Date+" "+e.Time)
			if err != nil {
				continue
			}
			place := ""
			if len(e.ServiceArea) > 0 {
				place = e.ServiceArea[0].Description
			}
			out = append(out, Event{Key: e.TypeCode + "@" + e.Date + "T" + e.Time, Status: dhlStatus(e.TypeCode), Description: e.Description, Location: place, OccurredAt: at.UTC()})
		}
	}
	return out, nil
}

// ParseWebhook refuses: MyDHL has no signed tracking push; polling carries it.
func (*DHL) ParseWebhook([]byte, string) (string, []Event, error) {
	return "", nil, ErrBadSignature
}
