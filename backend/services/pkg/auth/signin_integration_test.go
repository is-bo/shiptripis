//go:build integration

package auth

import (
	"context"
	"os"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// The check against Django's own table, as contracts/sql/schema.sql defines it.
func TestLiveSignInsReadsTheSignInRow(t *testing.T) {
	raw := os.Getenv("NOTIFICATION_TEST_DATABASE_URL")
	if raw == "" {
		t.Skip("NOTIFICATION_TEST_DATABASE_URL requires a database loaded with schema.sql")
	}
	ctx := context.Background()
	conn, err := pgx.Connect(ctx, raw)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close(ctx) }()
	tx, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	// Foreign keys are deferred, so the rows need no account.
	defer func() { _ = tx.Rollback(ctx) }()
	live, ended := uuid.New(), uuid.New()
	if _, err := tx.Exec(ctx, `INSERT INTO accounts_sign_in_session
 (id, user_id, created_at, ended_at, previous_refresh_jti)
 VALUES ($1, 7, now(), NULL, ''), ($2, 7, now(), now(), '')`, live, ended); err != nil {
		t.Fatal(err)
	}
	for name, tt := range map[string]struct {
		userID int64
		sid    string
		want   bool
	}{
		"live, as Django writes it": {7, strings.ReplaceAll(live.String(), "-", ""), true},
		"ended":                     {7, ended.String(), false},
		"another member's":          {8, live.String(), false},
		"unknown":                   {7, uuid.NewString(), false},
		"missing":                   {7, "", false},
	} {
		got, err := LiveSignIns(tx)(ctx, &Claims{UserID: tt.userID, SignInID: tt.sid})
		if err != nil || got != tt.want {
			t.Errorf("%s: live = %v, %v; want %v", name, got, err, tt.want)
		}
	}
}
