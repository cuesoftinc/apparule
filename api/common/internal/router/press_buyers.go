package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// pressBuyerRoutes are the press, accreditation, press kit, buyer and wholesale routes.
func pressBuyerRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/v1/me/press-profile":                          h.MyPress,
		"PUT /api/v1/me/press-profile":                          h.SavePress,
		"DELETE /api/v1/me/press-profile":                       h.LeavePress,
		"POST /api/v1/me/press-profile/verification":            h.RequestPressVerification,
		"GET /api/v1/press/{username}":                          h.PublicPress,
		"GET /api/v1/press/replays":                             h.PressReplays,
		"GET /api/v1/staff/verifications":                       h.VerificationQueue,
		"POST /api/v1/staff/verifications/{kind}/{username}":    h.DecideVerification,
		"POST /api/v1/events/{id}/accreditations":               h.RequestAccreditation,
		"GET /api/v1/events/{id}/accreditations":                h.EventAccreditations,
		"POST /api/v1/accreditations/{id}/approve":              h.DecideAccreditation(true),
		"POST /api/v1/accreditations/{id}/decline":              h.DecideAccreditation(false),
		"DELETE /api/v1/accreditations/{id}":                    h.WithdrawAccreditation,
		"GET /api/v1/me/accreditations":                         h.MyAccreditations,
		"PUT /api/v1/posts/{id}/press-early-access":             h.SetPressEarlyAccess,
		"GET /api/v1/designers/{username}/press-kit":            h.DesignerPressKit,
		"PUT /api/v1/me/press-kit":                              h.SaveDesignerPressKit,
		"GET /api/v1/events/{id}/press-kit":                     h.EventPressKit,
		"PUT /api/v1/events/{id}/press-kit":                     h.SaveEventPressKit,
		"POST /api/v1/press-kits/{id}/images":                   h.AddKitImage,
		"DELETE /api/v1/press-kits/{id}/images/{image}":         h.DeleteKitImage,
		"GET /api/v1/me/buyer-profile":                          h.MyBuyer,
		"PUT /api/v1/me/buyer-profile":                          h.SaveBuyer,
		"DELETE /api/v1/me/buyer-profile":                       h.LeaveBuyer,
		"POST /api/v1/me/buyer-profile/verification":            h.RequestBuyerVerification,
		"GET /api/v1/me/wholesale":                              h.MyWholesale,
		"PUT /api/v1/me/wholesale":                              h.SaveWholesale,
		"PUT /api/v1/me/wholesale/looks/{post_id}":              h.SaveLookWholesale,
		"DELETE /api/v1/me/wholesale/looks/{post_id}":           h.DeleteLookWholesale,
		"GET /api/v1/designers/{username}/wholesale":            h.DesignerWholesale,
		"POST /api/v1/designers/{username}/wholesale-inquiries": h.StartInquiry,
		"GET /api/v1/me/wholesale-inquiries":                    h.MyInquiries,
		"GET /api/v1/wholesale-inquiries/{id}":                  h.Inquiry,
		"POST /api/v1/wholesale-inquiries/{id}/messages":        h.ReplyInquiry,
		"POST /api/v1/wholesale-inquiries/{id}/close":           h.CloseInquiry,
	}
}
