package repository

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// BodyLookRow is what a customer chose for their 3D body; a nil field is not chosen yet.
type BodyLookRow struct {
	// Choice is the body the account chose (women, men or neutral); nil for a customer with no account, such as a designer's client.
	Choice     *string
	Hair       *string
	HairColour *string
	SkinTone   *string
}

// CustomerBodyLook reads the template, the account's body choice and the look of one customer.
func CustomerBodyLook(ctx context.Context, tx pgx.Tx, customerID string) (*string, BodyLookRow, error) {
	var t *string
	var l BodyLookRow
	err := tx.QueryRow(ctx, `SELECT c.measurement_template, a.body_choice, c.body_hair, c.body_hair_colour, c.body_skin_tone
		FROM customer c LEFT JOIN account a ON a.id = c.account_id WHERE c.id = $1`, customerID).
		Scan(&t, &l.Choice, &l.Hair, &l.HairColour, &l.SkinTone)
	return t, l, translate(err)
}

// SetCustomerBodyLook stores the look as given: a nil field clears that choice.
func SetCustomerBodyLook(ctx context.Context, tx pgx.Tx, customerID string, l BodyLookRow) error {
	_, err := tx.Exec(ctx, `UPDATE customer SET body_hair = $2, body_hair_colour = $3, body_skin_tone = $4 WHERE id = $1`,
		customerID, l.Hair, l.HairColour, l.SkinTone)
	return translate(err)
}
