package notification

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"firebase.google.com/go/v4/messaging"
)

// ── NewFirebaseSender: fail-loud at boot (CLAUDE.md §9) ──────────────────────

func TestNewFirebaseSenderValidation(t *testing.T) {
	ctx := context.Background()

	t.Run("empty credentials path errors", func(t *testing.T) {
		_, err := NewFirebaseSender(ctx, "proj", "", nil)
		if err == nil || !strings.Contains(err.Error(), "credentials path is required") {
			t.Fatalf("err = %v, want 'credentials path is required'", err)
		}
	})

	t.Run("unreadable credentials file errors", func(t *testing.T) {
		_, err := NewFirebaseSender(ctx, "proj", "/nonexistent/does-not-exist.json", nil)
		if err == nil {
			t.Fatal("expected error on unreadable credentials file")
		}
		// firebase.NewApp defers file read to first use, so the failure may
		// surface either at NewApp or app.Messaging — either way it must be
		// a non-nil error wrapped with our fcm: prefix.
		if !strings.Contains(err.Error(), "fcm:") {
			t.Fatalf("err = %v, want fcm:-prefixed", err)
		}
	})

	t.Run("invalid JSON credentials errors", func(t *testing.T) {
		dir := t.TempDir()
		bad := filepath.Join(dir, "creds.json")
		if err := os.WriteFile(bad, []byte("{not valid service account json"), 0o600); err != nil {
			t.Fatalf("write temp creds: %v", err)
		}
		_, err := NewFirebaseSender(ctx, "proj", bad, nil)
		if err == nil {
			t.Fatal("expected error on invalid credentials JSON")
		}
		if !strings.Contains(err.Error(), "fcm:") {
			t.Fatalf("err = %v, want fcm:-prefixed", err)
		}
	})
}

// ── Send: batch-response branch semantics ───────────────────────────────────

// fakeMulticaster drives firebaseSender.Send without a live FCM project.
type fakeMulticaster struct {
	resp   *messaging.BatchResponse
	err    error
	called int
	gotMsg *messaging.MulticastMessage
}

func (f *fakeMulticaster) SendEachForMulticast(_ context.Context, m *messaging.MulticastMessage) (*messaging.BatchResponse, error) {
	f.called++
	f.gotMsg = m
	return f.resp, f.err
}

func newTestSender(fake *fakeMulticaster) *firebaseSender {
	return &firebaseSender{
		client:           fake,
		log:              discardLogger(),
		isPermanentToken: func(error) bool { return false },
	}
}

func samplePayload() FCMPayload {
	return FCMPayload{
		EventID:           "evt-1",
		UserID:            42,
		Tokens:            []string{"tokA", "tokB"},
		DeviceIDs:         []int64{101, 102},
		TokenFingerprints: []string{"fpA", "fpB"},
		SessionIDs:        []string{"sign-in-A", "sign-in-B"},
		Title:             "hi",
		Body:              "there",
		AndroidChannelID:  "messages",
		Data:              map[string]string{"route": "/chat/7"},
	}
}

func TestFirebaseSenderSend(t *testing.T) {
	ctx := context.Background()

	t.Run("empty token list is a no-op", func(t *testing.T) {
		fake := &fakeMulticaster{}
		s := newTestSender(fake)
		p := samplePayload()
		p.Tokens = nil
		if _, err := s.Send(ctx, p); err != nil {
			t.Fatalf("Send = %v, want nil", err)
		}
		if fake.called != 0 {
			t.Fatalf("multicast called %d times, want 0 for empty tokens", fake.called)
		}
	})

	t.Run("all tokens succeed returns nil", func(t *testing.T) {
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 2,
			FailureCount: 0,
			Responses: []*messaging.SendResponse{
				{Success: true, MessageID: "m1"},
				{Success: true, MessageID: "m2"},
			},
		}}
		s := newTestSender(fake)
		result, err := s.Send(ctx, samplePayload())
		if err != nil {
			t.Fatalf("Send = %v, want nil", err)
		}
		if len(result.SuccessfulDeviceIDs) != 2 {
			t.Fatalf("successful devices = %v, want [101 102]", result.SuccessfulDeviceIDs)
		}
		if len(result.SuccessfulTokenFingerprints) != 2 || result.SuccessfulTokenFingerprints[0] != "fpA" {
			t.Fatalf("successful fingerprints = %v, want [fpA fpB]", result.SuccessfulTokenFingerprints)
		}
		if fake.called != 1 {
			t.Fatalf("multicast called %d times, want 1", fake.called)
		}
		// Payload fields must flow through to the multicast message.
		if fake.gotMsg == nil || len(fake.gotMsg.Tokens) != 2 {
			t.Fatalf("message tokens = %+v, want 2", fake.gotMsg)
		}
		if fake.gotMsg.Notification == nil || fake.gotMsg.Notification.Title != "hi" {
			t.Fatalf("notification = %+v, want title 'hi'", fake.gotMsg.Notification)
		}
		if fake.gotMsg.Data["route"] != "/chat/7" {
			t.Fatalf("data = %+v, want route '/chat/7'", fake.gotMsg.Data)
		}
		if fake.gotMsg.Android == nil || fake.gotMsg.Android.Notification.ChannelID != "messages" {
			t.Fatalf("android config = %+v, want messages channel", fake.gotMsg.Android)
		}
	})

	t.Run("partial transient failure returns only its retry index", func(t *testing.T) {
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 1,
			FailureCount: 1,
			Responses: []*messaging.SendResponse{
				{Success: true, MessageID: "m1"},
				{Success: false, Error: errors.New("token boom")},
			},
		}}
		s := newTestSender(fake)
		result, err := s.Send(ctx, samplePayload())
		if err != nil {
			t.Fatalf("Send = %v, want nil on partial failure", err)
		}
		if len(result.RetryTokenIndexes) != 1 || result.RetryTokenIndexes[0] != 1 {
			t.Fatalf("retry indexes = %v, want [1]", result.RetryTokenIndexes)
		}
	})

	t.Run("all tokens fail returns error (kept in PEL for sweep)", func(t *testing.T) {
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 0,
			FailureCount: 2,
			Responses: []*messaging.SendResponse{
				{Success: false, Error: errors.New("boom1")},
				{Success: false, Error: errors.New("boom2")},
			},
		}}
		s := newTestSender(fake)
		_, err := s.Send(ctx, samplePayload())
		if err == nil || !strings.Contains(err.Error(), "all 2 tokens failed transiently") {
			t.Fatalf("err = %v, want transient all-failed error", err)
		}
		if !strings.Contains(err.Error(), "evt-1") {
			t.Fatalf("err = %v, want event id in message", err)
		}
	})

	t.Run("transport error returns error and surfaces event id", func(t *testing.T) {
		fake := &fakeMulticaster{err: errors.New("network down")}
		s := newTestSender(fake)
		_, err := s.Send(ctx, samplePayload())
		if err == nil || !strings.Contains(err.Error(), "multicast send") {
			t.Fatalf("err = %v, want 'multicast send'", err)
		}
		if !strings.Contains(err.Error(), "network down") {
			t.Fatalf("err = %v, want wrapped transport error", err)
		}
		if !strings.Contains(err.Error(), "evt-1") {
			t.Fatalf("err = %v, want event id in message", err)
		}
	})

	t.Run("permanently invalid tokens are reported and not retried", func(t *testing.T) {
		permanent := errors.New("unregistered")
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 0,
			FailureCount: 2,
			Responses: []*messaging.SendResponse{
				{Success: false, Error: permanent},
				{Success: false, Error: permanent},
			},
		}}
		s := newTestSender(fake)
		s.isPermanentToken = func(err error) bool { return errors.Is(err, permanent) }
		result, err := s.Send(ctx, samplePayload())
		if err != nil {
			t.Fatalf("Send = %v, want nil for permanent failures", err)
		}
		if len(result.InvalidDeviceIDs) != 2 || result.InvalidDeviceIDs[0] != 101 || result.InvalidDeviceIDs[1] != 102 {
			t.Fatalf("invalid devices = %v, want [101 102]", result.InvalidDeviceIDs)
		}
		if len(result.InvalidTokenFingerprints) != 2 || result.InvalidTokenFingerprints[1] != "fpB" {
			t.Fatalf("invalid fingerprints = %v, want [fpA fpB]", result.InvalidTokenFingerprints)
		}
	})

	t.Run("a tagged reminder is the visible push the app replaces", func(t *testing.T) {
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 2,
			FailureCount: 0,
			Responses: []*messaging.SendResponse{
				{Success: true, MessageID: "m1"},
				{Success: true, MessageID: "m2"},
			},
		}}
		s := newTestSender(fake)
		p := samplePayload()
		p.AndroidTag = "wassla.reminder.5"
		p.CollapseKey = "shiptrip_activity"
		p.APNSCategory = "wassla.reminder.DRIVE.departed"
		if _, err := s.Send(ctx, p); err != nil {
			t.Fatalf("Send = %v, want nil", err)
		}
		msg := fake.gotMsg
		if msg.Notification == nil || msg.Notification.Title != "hi" || msg.Notification.Body != "there" {
			t.Fatalf("notification = %+v, want the visible title and body", msg.Notification)
		}
		if msg.Android == nil || msg.Android.Priority != "high" {
			t.Fatalf("android config = %+v, want high priority", msg.Android)
		}
		if msg.Android.Notification == nil {
			t.Fatal("android notification = nil, want the block Android draws")
		}
		if got := msg.Android.Notification.Tag; got != "wassla.reminder.5" {
			t.Fatalf("android tag = %q, want wassla.reminder.5", got)
		}
		if got := msg.Android.Notification.ChannelID; got != "messages" {
			t.Fatalf("android channel = %q, want messages", got)
		}
		if msg.Android.CollapseKey != "shiptrip_activity" {
			t.Fatalf("collapse key = %q, want shiptrip_activity", msg.Android.CollapseKey)
		}
		if msg.APNS == nil || msg.APNS.Payload == nil || msg.APNS.Payload.Aps == nil {
			t.Fatalf("apns = %+v, want the category for iOS", msg.APNS)
		}
		// The alert is the notification block's; APNs only names the buttons.
		if alert := msg.APNS.Payload.Aps.Alert; alert != nil {
			t.Fatalf("apns alert = %+v, want none (the notification block supplies it)", alert)
		}
		if got := msg.APNS.Payload.Aps.Category; got != "wassla.reminder.DRIVE.departed" {
			t.Fatalf("apns category = %q, want wassla.reminder.DRIVE.departed", got)
		}
		if msg.Data["route"] != "/chat/7" {
			t.Fatalf("data = %+v, want route '/chat/7'", msg.Data)
		}
	})

	t.Run("an untagged push is the ordinary visible shape", func(t *testing.T) {
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 2,
			FailureCount: 0,
			Responses: []*messaging.SendResponse{
				{Success: true, MessageID: "m1"},
				{Success: true, MessageID: "m2"},
			},
		}}
		s := newTestSender(fake)
		if _, err := s.Send(ctx, samplePayload()); err != nil {
			t.Fatalf("Send = %v, want nil", err)
		}
		msg := fake.gotMsg
		if msg.Notification == nil || msg.Notification.Title != "hi" || msg.Notification.Body != "there" {
			t.Fatalf("notification = %+v, want title 'hi' and body 'there'", msg.Notification)
		}
		if msg.Android == nil || msg.Android.Priority != "normal" {
			t.Fatalf("android config = %+v, want normal priority", msg.Android)
		}
		if msg.Android.Notification == nil || msg.Android.Notification.ChannelID != "messages" {
			t.Fatalf("android notification = %+v, want messages channel", msg.Android.Notification)
		}
		if msg.Android.Notification.Tag != "" {
			t.Fatalf("android tag = %q, want none", msg.Android.Notification.Tag)
		}
		if msg.APNS != nil {
			t.Fatalf("apns = %+v, want none without a category", msg.APNS)
		}
	})

	t.Run("per-token failures never log registration tokens", func(t *testing.T) {
		var logs bytes.Buffer
		fake := &fakeMulticaster{resp: &messaging.BatchResponse{
			SuccessCount: 1,
			FailureCount: 1,
			Responses: []*messaging.SendResponse{
				{Success: true, MessageID: "m1"},
				{Success: false, Error: errors.New("token boom")},
			},
		}}
		s := newTestSender(fake)
		s.log = slog.New(slog.NewTextHandler(&logs, nil))
		if _, err := s.Send(ctx, samplePayload()); err != nil {
			t.Fatalf("Send = %v, want nil", err)
		}
		if strings.Contains(logs.String(), "tokA") || strings.Contains(logs.String(), "tokB") {
			t.Fatalf("logs exposed an FCM registration token: %s", logs.String())
		}
	})
}

func TestTransientRetryPayload(t *testing.T) {
	payload, err := subsetPayload(samplePayload(), []int{1})
	if err != nil {
		t.Fatalf("subsetPayload = %v", err)
	}
	if len(payload.Tokens) != 1 || payload.Tokens[0] != "tokB" {
		t.Fatalf("retry tokens = %v, want [tokB]", payload.Tokens)
	}
	if len(payload.DeviceIDs) != 1 || payload.DeviceIDs[0] != 102 {
		t.Fatalf("retry device ids = %v, want [102]", payload.DeviceIDs)
	}
	if len(payload.TokenFingerprints) != 1 || payload.TokenFingerprints[0] != "fpB" {
		t.Fatalf("retry fingerprints = %v, want [fpB]", payload.TokenFingerprints)
	}
	if len(payload.SessionIDs) != 1 || payload.SessionIDs[0] != "sign-in-B" {
		t.Fatalf("retry sign-ins = %v, want [sign-in-B]", payload.SessionIDs)
	}
	if _, err := subsetPayload(samplePayload(), []int{2}); err == nil {
		t.Fatal("out-of-range retry index should fail")
	}
}

// The stream contract: Django tags the leg-reminder push with the
// notification the app replaces, and the worker must read the tag back off
// the entry.
func TestDecodePayloadAndroidTag(t *testing.T) {
	raw := `{"event_id":"evt-9","user_id":7,"tokens":["tok"],"device_ids":[101],` +
		`"token_fingerprints":["fp"],"session_ids":["sign-in"],` +
		`"title":"Have you boarded your flight?","body":"Confirm it.",` +
		`"android_tag":"wassla.reminder.9","apns_category":"wassla.reminder.FLIGHT.departed",` +
		`"data":{"answer_token":"signed-token","leg_id":"4"}}`
	p, err := decodePayload(map[string]any{"payload": raw})
	if err != nil {
		t.Fatalf("decodePayload = %v, want nil", err)
	}
	if p.AndroidTag != "wassla.reminder.9" {
		t.Fatalf("android_tag = %q, want wassla.reminder.9", p.AndroidTag)
	}
	if p.APNSCategory != "wassla.reminder.FLIGHT.departed" {
		t.Fatalf("apns_category = %q, want wassla.reminder.FLIGHT.departed", p.APNSCategory)
	}
	if p.Data["answer_token"] != "signed-token" {
		t.Fatalf("data = %+v, want the answer token", p.Data)
	}
}

// firebaseSender must satisfy the FCMSender swap point.
func TestFirebaseSenderSatisfiesInterface(t *testing.T) {
	var _ FCMSender = (*firebaseSender)(nil)
}
