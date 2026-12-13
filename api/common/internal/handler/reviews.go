package handler

import "net/http"

// Reviews (R48): POST /requests/{id}/review, POST /requests/{id}/review-photos/tickets,
// POST /reviews/{id}/reply, GET /profiles/{username}/reviews and GET /posts/{id}/reviews.

func (h *Handlers) CreateReview(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Rating   int      `json:"rating"`
		Body     string   `json:"body"`
		PhotoIDs []string `json:"photo_ids"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateReview(r.Context(), principal(r), r.PathValue("id"), in.Rating, in.Body, in.PhotoIDs)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) StartReviewPhoto(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Count int `json:"count"`
	}
	decodeQuiet(r, &in)
	out, err := h.S.StartReviewPhoto(r.Context(), principal(r), r.PathValue("id"), in.Count)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) ReplyToReview(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Body string `json:"body"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ReplyToReview(r.Context(), principal(r), r.PathValue("id"), in.Body)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) DesignerReviews(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.DesignerReviews(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PostReviews(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PostReviews(r.Context(), principal(r), r.PathValue("id"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}
