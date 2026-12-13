package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// pressBuyerRoutes are the press, accreditation, press kit, buyer and wholesale routes.
func pressBuyerRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/v1/me/press-profile":                              h.MyPress,
		"PUT /api/v1/me/press-profile":                              h.SavePress,
		"DELETE /api/v1/me/press-profile":                           h.LeavePress,
		"POST /api/v1/me/press-profile/verification":                h.RequestPressVerification,
		"GET /api/v1/press/{username}":                              h.PublicPress,
		"GET /api/v1/press/replays":                                 h.PressReplays,
		"GET /api/v1/staff/verifications":                           h.VerificationQueue,
		"POST /api/v1/staff/verifications/{kind}/{username}":        h.DecideVerification,
		"POST /api/v1/events/{id}/accreditations":                   h.RequestAccreditation,
		"GET /api/v1/events/{id}/accreditations":                    h.EventAccreditations,
		"GET /api/v1/live/{id}/press-access":                        h.PressLiveAccess,
		"POST /api/v1/accreditations/{id}/approve":                  h.DecideAccreditation(true),
		"POST /api/v1/accreditations/{id}/decline":                  h.DecideAccreditation(false),
		"DELETE /api/v1/accreditations/{id}":                        h.WithdrawAccreditation,
		"GET /api/v1/me/accreditations":                             h.MyAccreditations,
		"PUT /api/v1/posts/{id}/press-early-access":                 h.SetPressEarlyAccess,
		"GET /api/v1/designers/{username}/press-kit":                h.DesignerPressKit,
		"PUT /api/v1/me/press-kit":                                  h.SaveDesignerPressKit,
		"GET /api/v1/events/{id}/press-kit":                         h.EventPressKit,
		"PUT /api/v1/events/{id}/press-kit":                         h.SaveEventPressKit,
		"POST /api/v1/press-kits/{id}/images":                       h.AddKitImage,
		"DELETE /api/v1/press-kits/{id}/images/{image}":             h.DeleteKitImage,
		"GET /api/v1/press-kits/{id}/downloads":                     h.KitDownloads,
		"GET /api/v1/press-kits/{id}/downloads/{file}":              h.KitDownload,
		"GET /api/v1/me/buyer-profile":                              h.MyBuyer,
		"PUT /api/v1/me/buyer-profile":                              h.SaveBuyer,
		"DELETE /api/v1/me/buyer-profile":                           h.LeaveBuyer,
		"POST /api/v1/me/buyer-profile/verification":                h.RequestBuyerVerification,
		"GET /api/v1/me/wholesale":                                  h.MyWholesale,
		"PUT /api/v1/me/wholesale":                                  h.SaveWholesale,
		"PUT /api/v1/me/wholesale/looks/{post_id}":                  h.SaveLookWholesale,
		"DELETE /api/v1/me/wholesale/looks/{post_id}":               h.DeleteLookWholesale,
		"GET /api/v1/designers/{username}/wholesale":                h.DesignerWholesale,
		"POST /api/v1/designers/{username}/wholesale-inquiries":     h.StartInquiry,
		"GET /api/v1/me/wholesale-inquiries":                        h.MyInquiries,
		"GET /api/v1/wholesale-inquiries/{id}":                      h.Inquiry,
		"POST /api/v1/wholesale-inquiries/{id}/messages":            h.ReplyInquiry,
		"POST /api/v1/wholesale-inquiries/{id}/close":               h.CloseInquiry,
		"POST /api/v1/designers/{username}/wholesale-orders":        h.CreateWholesaleOrder,
		"GET /api/v1/me/wholesale-orders":                           h.MyWholesaleOrders,
		"GET /api/v1/wholesale-orders/{id}":                         h.WholesaleOrder,
		"POST /api/v1/wholesale-orders/{id}/accept":                 h.AcceptWholesaleOrder,
		"POST /api/v1/wholesale-orders/{id}/decline":                h.DeclineWholesaleOrder,
		"POST /api/v1/wholesale-orders/{id}/cancel":                 h.CancelWholesaleOrder,
		"POST /api/v1/wholesale-orders/{id}/fulfill":                h.FulfillWholesaleOrder,
		"POST /api/v1/designers/{username}/sample-requests":         h.RequestSample,
		"GET /api/v1/me/sample-requests":                            h.MySampleRequests,
		"POST /api/v1/sample-requests/{id}/approve":                 h.ApproveSample,
		"POST /api/v1/sample-requests/{id}/decline":                 h.DeclineSample,
		"POST /api/v1/sample-requests/{id}/ship":                    h.ShipSample,
		"GET /api/v1/designers/{username}/wholesale/line-sheet.csv": h.LineSheet,
	}
}
