package auth

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// SignInCheck reports whether the sign-in a token came from is still live.
type SignInCheck func(ctx context.Context, c *Claims) (bool, error)

// LiveSignIns reads Django's accounts_sign_in_session. A sign-out, a new
// password, a ban and a deletion all end the row (apps/accounts/sessions.py),
// so a sign-in is live exactly when its row says so.
func LiveSignIns(db interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}) SignInCheck {
	return func(ctx context.Context, c *Claims) (bool, error) {
		id, err := uuid.Parse(c.SignInID)
		if err != nil {
			return false, nil
		}
		var live bool
		err = db.QueryRow(ctx,
			`SELECT EXISTS (SELECT 1 FROM accounts_sign_in_session
			 WHERE id = $1 AND user_id = $2 AND ended_at IS NULL)`,
			id.String(), c.UserID).Scan(&live)
		if err != nil {
			return false, fmt.Errorf("sign-in check: %w", err)
		}
		return live, nil
	}
}
