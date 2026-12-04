package notification

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strconv"
	"sync"
	"time"

	"shiptrip/pkg/metrics"
	"shiptrip/pkg/redisbus"
	"shiptrip/pkg/retry"
)

// Consumer is the G1 FCM-fallback worker (CLAUDE.md §2 G1).
//
// Path per event:
//  1. XReadGroup pulls a message off the durable stream Django writes to
//     (default `notif:fcm`).
//  2. Wait `DeliverGracePeriod` so the WS-owning pod has a chance to
//     write `delivered:<event_id>:<user_id>` if the user has a live socket.
//  3. Check that per-recipient key — if set, the user got the WS push and
//     FCM would be a duplicate. XAck and move on.
//  4. Keep only the phones still switched on for the recipient with the
//     same token and the same sign-in (DeviceRegistry); with none left,
//     XAck and drop. A partial retry is checked again the same way.
//  5. Send to those via the configured Firebase Admin client. On
//     success, XAck. On failure, leave in the PEL so the sweeper retries.
//
// A separate `Sweep` goroutine runs XAUTOCLAIM every `SweepInterval` to
// reclaim PEL entries idle longer than `SweepMinIdle` — covers the case
// where a pod crashed after XReadGroup but before XAck.
type Consumer struct {
	rdb            streamClient
	sender         FCMSender
	devices        DeviceRegistry
	stream         string
	group          string
	name           string
	log            *slog.Logger
	metrics        *metrics.Group
	deliverGrace   time.Duration
	sweepMinIdle   time.Duration
	sweepInterval  time.Duration
	feedbackStream string
	heartbeatKey   string

	// maxEntryAge, retryBase and retryCeiling bound retries; see the
	// constants of the same names. Fields only so tests can shrink them.
	maxEntryAge  time.Duration
	retryBase    time.Duration
	retryCeiling time.Duration

	// sendBudget is the longest a handler can still hold an entry once it
	// commits to sending (sendTimeout + ackTimeout). A field only so tests
	// that shrink sweepMinIdle can shrink it too; see handle.
	sendBudget time.Duration

	// sem bounds concurrent handle() goroutines so a slow FCM endpoint
	// can't grow goroutines without limit. wg tracks them so Run/Sweep
	// don't return until in-flight handlers finish — XAck on a cancelled
	// ctx would re-deliver via the sweeper.
	sem chan struct{}
	wg  sync.WaitGroup
}

// streamClient is the Redis surface the consumer drives (satisfied by
// *redisbus.Client). Unit tests substitute a fake to exercise group recovery
// and the sweeper's cursor without a live Redis.
type streamClient interface {
	XGroupCreate(ctx context.Context, stream, group, start string) error
	XReadGroup(ctx context.Context, args redisbus.XReadGroupArgs) ([]redisbus.StreamMessage, error)
	XAutoClaim(ctx context.Context, args redisbus.XAutoClaimArgs) ([]redisbus.StreamMessage, string, error)
	XAck(ctx context.Context, stream, group string, ids ...string) error
	XAddCapped(ctx context.Context, stream string, maxLen int64, fields map[string]any) (string, error)
	Exists(ctx context.Context, key string) (bool, error)
	SetEX(ctx context.Context, key string, value any, ttl time.Duration) error
}

// ConsumerConfig wires the runtime knobs. Defaults match CLAUDE.md G1
// guidance; override only with a reason.
type ConsumerConfig struct {
	Stream         string
	ConsumerGroup  string
	ConsumerName   string
	FeedbackStream string
	// Sender is the actual FCM HTTP backend. Pass nil to install the
	// LogOnlySender stub for local stream-flow tests.
	Sender FCMSender
	// Metrics receives the drop/defer counters. Optional: nil disables them.
	// cmd/notification passes the service group its ws_stats line logs.
	Metrics *metrics.Group
	// Devices says which of a push's phones are still the recipient's when
	// it is about to be sent. Required: cmd/notification passes
	// PostgresDevices.
	Devices DeviceRegistry
}

// DeviceRegistry answers, at send time, whether the phones a queued push
// names still belong to its recipient.
//
// A push is queued with the raw tokens of the recipient's devices as they
// were then, and the sign-in that registered each. A sign-out, an account
// switch on the phone or a token rotation can switch a device off or hand it
// to another sign-in while the entry waits in the stream (the delivery grace,
// a retry, a reclaim), and sending it anyway would put account A's
// notification on a phone B now holds, or on a sign-in of A's that never
// received it.
type DeviceRegistry interface {
	// StillBound reports, for each device of p, whether it is still switched
	// on for p.UserID with the token fingerprint and the sign-in p was
	// queued with.
	StillBound(ctx context.Context, p FCMPayload) ([]bool, error)
}

// Default timings — tracked here so changes are diff-reviewable.
const (
	// DeliverGracePeriod is the wait between stream read and the
	// delivered-key check. CLAUDE.md G1 specifies 2s — must be greater
	// than the typical Redis pub/sub fan-out + WS write latency.
	DeliverGracePeriod = 2 * time.Second

	// SweepMinIdle is the PEL idle threshold before XAUTOCLAIM reclaims.
	// 60s per CLAUDE.md G1 ("entries idle > 60s").
	SweepMinIdle = 60 * time.Second

	// SweepInterval is how often the sweeper runs. 30s per CLAUDE.md G1.
	SweepInterval = 30 * time.Second

	// xreadBlock bounds the XReadGroup BLOCK so graceful shutdown isn't
	// held for the full server timeout. ctx cancellation only takes
	// effect after Block elapses (see redisbus.XReadGroupArgs comment).
	xreadBlock = 2 * time.Second

	// xreadCount is the batch size per loop. Each entry's grace period
	// runs concurrently up to handleConcurrency, so the loop latency is
	// roughly grace + send (not grace × count).
	xreadCount = 16

	// handleConcurrency bounds in-flight handle() goroutines per pod.
	// Each in-flight handler holds one entry from the PEL and at most
	// one FCM HTTP call's worth of memory. 32 gives ~16 batch + a small
	// buffer; raise if FCM RTT dominates and throughput falls behind.
	handleConcurrency = 32

	// MaxEntryAge is how long a stream entry keeps being retried. Nothing
	// else bounds a PEL retry: the sweeper reclaims a failing entry every
	// ~60-90s for as long as the stream holds it. A push is a best-effort
	// nudge beside the durable in-app notification row, and one that is an
	// hour late is noise, so an older entry is acked and dropped (logged).
	MaxEntryAge = time.Hour

	// maxPartialRetries caps the chain of smaller entries a partially failed
	// multicast re-enqueues for its transiently failed tokens. Without it a
	// token that fails with a non-permanent code on every try (a sender-ID
	// mismatch, an APNs credential fault) loops every grace period forever.
	maxPartialRetries = 5

	// retryBase and retryCeiling space those re-enqueued attempts: 5s, 10s,
	// 20s, then 30s, each with jitter. The ceiling plus sendTimeout must stay
	// under SweepMinIdle, or the sweeper would reclaim an entry this worker
	// is still waiting on and push it twice; a unit test pins that.
	retryBase    = 5 * time.Second
	retryCeiling = 30 * time.Second
)

// NewConsumer builds a Consumer with sensible defaults. Run creates the
// stream/group if missing (idempotent, starting at redisbus.GroupStartID).
func NewConsumer(rdb *redisbus.Client, cfg ConsumerConfig, log *slog.Logger) *Consumer {
	if log == nil {
		log = slog.Default()
	}
	if cfg.Stream == "" {
		cfg.Stream = "notif:fcm"
	}
	if cfg.ConsumerGroup == "" {
		cfg.ConsumerGroup = "notif-fcm-workers"
	}
	if cfg.ConsumerName == "" {
		cfg.ConsumerName = "notif-fcm-1"
	}
	if cfg.FeedbackStream == "" {
		cfg.FeedbackStream = "notif:fcm:results"
	}
	sender := cfg.Sender
	if sender == nil {
		sender = LogOnlySender{Log: log}
	}
	if cfg.Devices == nil {
		panic("notification: ConsumerConfig.Devices is required")
	}
	return &Consumer{
		rdb:            rdb,
		sender:         sender,
		devices:        cfg.Devices,
		stream:         cfg.Stream,
		group:          cfg.ConsumerGroup,
		name:           cfg.ConsumerName,
		log:            log,
		metrics:        cfg.Metrics,
		deliverGrace:   DeliverGracePeriod,
		sweepMinIdle:   SweepMinIdle,
		sweepInterval:  SweepInterval,
		feedbackStream: cfg.FeedbackStream,
		heartbeatKey:   "fcm:worker:" + cfg.ConsumerName,
		maxEntryAge:    MaxEntryAge,
		retryBase:      retryBase,
		retryCeiling:   retryCeiling,
		sendBudget:     sendTimeout + ackTimeout,
		sem:            make(chan struct{}, handleConcurrency),
	}
}

// Run is the main consumer loop. Blocks until ctx is cancelled and
// every in-flight handler has finished. Run the sweeper in a separate
// goroutine via Sweep — they share the consumer name but read the
// stream independently (XAUTOCLAIM reassigns to the caller's consumer).
func (c *Consumer) Run(ctx context.Context) error {
	if err := c.ensureGroup(ctx); err != nil {
		return fmt.Errorf("fcm: xgroup create: %w", err)
	}
	c.log.Info("fcm consumer started",
		"stream", c.stream, "group", c.group, "consumer", c.name)
	defer c.wg.Wait()
	c.heartbeat(ctx)

	for {
		if err := ctx.Err(); err != nil {
			return nil
		}
		msgs, err := c.rdb.XReadGroup(ctx, redisbus.XReadGroupArgs{
			Group:    c.group,
			Consumer: c.name,
			Stream:   c.stream,
			ID:       ">",
			Count:    xreadCount,
			Block:    xreadBlock,
		})
		if err != nil {
			if errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
				return nil
			}
			if redisbus.IsNoGroup(err) {
				// The shared Redis lost the stream or group under a running
				// worker. Recreate it; the next read resumes immediately.
				c.log.Warn("fcm consumer group missing; recreating",
					"stream", c.stream, "group", c.group)
				if err = c.ensureGroup(ctx); err == nil {
					continue
				}
			}
			c.log.Error("fcm xreadgroup", "err", err)
			// Tight loop on a broken Redis would be wasteful — pause briefly
			// before retrying so we don't burn CPU during an outage.
			select {
			case <-ctx.Done():
				return nil
			case <-time.After(time.Second):
			}
			continue
		}
		c.heartbeat(ctx)
		// XREADGROUP starts each entry's PEL idle clock now, not when a
		// handler slot frees up; handle measures its sweeper deadline from here.
		readAt := time.Now()
		for _, m := range msgs {
			if !c.dispatchHandle(ctx, m, readAt) {
				return nil
			}
		}
	}
}

// ensureGroup creates the stream and group if either is missing. See
// redisbus.GroupStartID for why the start is neither "$" nor "0".
func (c *Consumer) ensureGroup(ctx context.Context) error {
	return c.rdb.XGroupCreate(ctx, c.stream, c.group, redisbus.GroupStartID(time.Now()))
}

// Sweep runs XAUTOCLAIM on a fixed interval, reclaiming PEL entries from
// dead pods. Returns when ctx is cancelled. Run and Sweep share the same
// in-flight WaitGroup, so the first to return waits for both fleets of
// handlers — main.go must call ctx-cancel on both before joining.
func (c *Consumer) Sweep(ctx context.Context) error {
	t := time.NewTicker(c.sweepInterval)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-t.C:
			c.sweepOnce(ctx)
		}
	}
}

func (c *Consumer) sweepOnce(ctx context.Context) {
	start := "0-0"
	for {
		msgs, next, err := c.rdb.XAutoClaim(ctx, redisbus.XAutoClaimArgs{
			Stream:   c.stream,
			Group:    c.group,
			Consumer: c.name,
			MinIdle:  c.sweepMinIdle,
			Start:    start,
			Count:    xreadCount,
		})
		if err != nil {
			if !errors.Is(err, context.Canceled) {
				c.log.Warn("fcm sweep", "err", err)
			}
			return
		}
		// XAUTOCLAIM resets each claimed entry's idle clock.
		claimedAt := time.Now()
		for _, m := range msgs {
			if !c.dispatchHandle(ctx, m, claimedAt) {
				return
			}
		}
		// "0-0" sentinel means the scan finished — XAUTOCLAIM signals
		// completion this way per Redis docs.
		if next == "" || next == "0-0" {
			return
		}
		start = next
	}
}

// dispatchHandle acquires a slot in the semaphore and spawns a handler.
// Returns false iff ctx was cancelled while waiting for a slot — the
// caller should stop pulling new work in that case. The PEL entry stays
// claimed and the sweeper on the next pod will reclaim it. readAt is when
// Redis handed the entry to this consumer.
func (c *Consumer) dispatchHandle(ctx context.Context, m redisbus.StreamMessage, readAt time.Time) bool {
	select {
	case <-ctx.Done():
		return false
	case c.sem <- struct{}{}:
	}
	c.wg.Go(func() {
		defer func() { <-c.sem }()
		c.handle(ctx, m, readAt)
	})
	return true
}

// sendTimeout caps a single FCM Send. Detached from the parent ctx so a
// graceful shutdown mid-send still completes — a cancelled Send returns
// without acking the PEL entry, and the next pod's sweeper would push a
// duplicate to the same user. Send plus ack (12 s + 3 s) fits the
// notification service's 15 s shutdown budget, as the email consumer does.
const sendTimeout = 12 * time.Second

// ackTimeout caps the detached XAck after a send.
const ackTimeout = 3 * time.Second

// handle processes a single stream entry: wait, check delivered, send, ack.
// All errors are logged; only XAck failures leave the entry in the PEL
// for the sweeper. The delivered-key check is intentionally NOT a
// guarantee against duplicates — two pods can race the EXISTS, both
// see "not delivered", and both push. CLAUDE.md accepts this; the
// alternative (distributed lock per event) is far worse for V1.
//
// Once past the grace-period select we detach from the parent ctx — at
// that point we've committed to either acking or leaving in PEL, and a
// shutdown-cancelled Send would surface as a duplicate push on the next
// pod's sweep.
//
// readAt anchors the sweeper race. An entry can queue for a handler slot
// while all 32 are busy (some sleeping out a partial-retry backoff), and its
// PEL idle time keeps growing meanwhile. If the send could still be in
// flight when the entry passes SweepMinIdle, the sweeper would reclaim it and
// push the same notification again, so such an entry is left for the sweeper
// to hand to a fresh handler instead.
func (c *Consumer) handle(ctx context.Context, m redisbus.StreamMessage, readAt time.Time) {
	eventID := stringField(m.Values, "event_id")
	if eventID == "" {
		c.log.Warn("fcm: stream entry missing event_id; acking to drop", "id", m.ID)
		c.ack(m.ID)
		return
	}

	if age, ok := retry.EntryAge(m.ID, time.Now()); ok && age > c.maxEntryAge {
		c.count("fcm_stale_drops_total")
		c.log.Warn("fcm: entry outlived its retry window; acking to drop",
			"event_id", eventID, "id", m.ID, "age_seconds", int64(age.Seconds()))
		c.ack(m.ID)
		return
	}

	// Grace period — give the WS-owning pod a chance to mark delivered.
	// A re-enqueued partial retry waits out its backoff instead. This is
	// the one point we honor parent ctx: a fast shutdown here is free
	// (entry stays in PEL, next pod handles).
	attempt := retryAttempt(m.Values)
	wait := c.deliverGrace
	if attempt > 0 {
		wait = retry.Backoff(attempt, c.retryBase, c.retryCeiling)
	}
	// Checked before the wait too, so an entry that cannot make it does not
	// hold a slot for the whole backoff first.
	if c.sweeperWouldReclaim(eventID, m.ID, readAt, wait) {
		return
	}
	select {
	case <-ctx.Done():
		return
	case <-time.After(wait):
	}
	if c.sweeperWouldReclaim(eventID, m.ID, readAt, 0) {
		return
	}

	// From here on the parent ctx is replaced with a detached, bounded
	// context. Run's defer c.wg.Wait() already holds shutdown until handle
	// returns; detaching ensures Send sees its own deadline, not the
	// service-shutdown cancel.
	sendCtx, cancel := context.WithTimeout(context.Background(), sendTimeout)
	defer cancel()

	payload, err := decodePayload(m.Values)
	if err != nil {
		c.log.Warn("fcm: bad payload; acking to drop",
			"event_id", eventID, "id", m.ID, "err", err)
		c.ack(m.ID)
		return
	}
	if payload.EventID != eventID {
		c.log.Warn("fcm: payload event id mismatch; acking to drop",
			"event_id", eventID, "id", m.ID)
		c.ack(m.ID)
		return
	}

	delivered, err := c.rdb.Exists(sendCtx, fmt.Sprintf("delivered:%s:%d", eventID, payload.UserID))
	if err != nil {
		c.log.Warn("fcm: delivered check failed", "event_id", eventID, "err", err)
		// Don't ack — sweeper will reclaim and retry.
		return
	}
	if delivered {
		c.log.Debug("fcm: skipping; ws delivered", "event_id", eventID)
		c.ack(m.ID)
		return
	}

	payload, ok := c.stillBound(sendCtx, eventID, payload)
	if !ok {
		return
	}
	if len(payload.Tokens) == 0 {
		c.count("fcm_unbound_drops_total")
		c.log.Debug("fcm: no device still bound to the recipient; acking to drop",
			"event_id", eventID, "id", m.ID)
		c.ack(m.ID)
		return
	}

	result, err := c.sender.Send(sendCtx, payload)
	if err == nil && len(result.RetryTokenIndexes) > 0 && attempt >= maxPartialRetries {
		// The retry budget is spent. Ack below rather than re-enqueue: the
		// in-app notification row is the durable record, and these tokens
		// have failed on every try.
		c.count("fcm_partial_retry_exhausted_total")
		c.log.Warn("fcm: partial-retry budget exhausted; dropping failed tokens",
			"event_id", eventID, "attempt", attempt, "tokens", len(result.RetryTokenIndexes))
	} else if err == nil && len(result.RetryTokenIndexes) > 0 {
		retryPayload, retryErr := subsetPayload(payload, result.RetryTokenIndexes)
		if retryErr != nil {
			c.log.Warn("fcm: invalid partial-retry result; leaving original in PEL",
				"event_id", eventID, "err", retryErr)
			return
		}
		raw, retryErr := json.Marshal(retryPayload)
		if retryErr != nil {
			c.log.Warn("fcm: partial-retry encode failed; leaving original in PEL",
				"event_id", eventID, "err", retryErr)
			return
		}
		if _, retryErr = c.rdb.XAddCapped(sendCtx, c.stream, feedbackStreamMaxLen, map[string]any{
			"event_id": eventID,
			"user_id":  payload.UserID,
			"payload":  string(raw),
			"attempt":  attempt + 1,
		}); retryErr != nil {
			c.log.Warn("fcm: partial-retry enqueue failed; leaving original in PEL",
				"event_id", eventID, "err", retryErr)
			return
		}
	}
	if len(result.SuccessfulDeviceIDs) > 0 || len(result.InvalidDeviceIDs) > 0 {
		c.publishFeedback(sendCtx, payload.EventID, result)
	}
	if err != nil {
		c.log.Warn("fcm send failed; leaving in PEL for sweep",
			"event_id", eventID, "err", err)
		return
	}
	c.ack(m.ID)
}

// sweeperWouldReclaim reports whether waiting another `wait` and then
// sending could still be running when the entry's PEL idle time reaches
// sweepMinIdle. It logs and counts the deferral; the caller returns without
// acking so the sweeper redelivers the entry with a fresh idle clock.
func (c *Consumer) sweeperWouldReclaim(eventID, id string, readAt time.Time, wait time.Duration) bool {
	idle := time.Since(readAt)
	if idle+wait+c.sendBudget < c.sweepMinIdle {
		return false
	}
	c.count("fcm_send_deferred_total")
	c.log.Warn("fcm: too close to the sweeper's reclaim window; leaving in PEL",
		"event_id", eventID, "id", id, "idle_ms", idle.Milliseconds(), "wait_ms", wait.Milliseconds())
	return true
}

// count bumps a consumer counter when a metrics group is wired.
func (c *Consumer) count(name string) {
	if c.metrics != nil {
		c.metrics.Counter(name, 1)
	}
}

const feedbackStreamMaxLen = int64(10_000)

func (c *Consumer) publishFeedback(ctx context.Context, eventID string, result SendResult) {
	payload, err := json.Marshal(map[string]any{
		"event_id":                      eventID,
		"successful_device_ids":         result.SuccessfulDeviceIDs,
		"successful_token_fingerprints": result.SuccessfulTokenFingerprints,
		"invalid_device_ids":            result.InvalidDeviceIDs,
		"invalid_token_fingerprints":    result.InvalidTokenFingerprints,
	})
	if err != nil {
		c.log.Warn("fcm: feedback encode failed", "event_id", eventID, "err", err)
		return
	}
	if _, err := c.rdb.XAddCapped(ctx, c.feedbackStream, feedbackStreamMaxLen, map[string]any{
		"event_id": eventID,
		"payload":  string(payload),
	}); err != nil {
		// A sent push must not be retried merely because cleanup telemetry
		// could not be queued; that would duplicate the user-visible message.
		c.log.Warn("fcm: feedback publish failed", "event_id", eventID, "err", err)
	}
}

const heartbeatTTL = 45 * time.Second

func (c *Consumer) heartbeat(ctx context.Context) {
	if err := c.rdb.SetEX(ctx, c.heartbeatKey, "1", heartbeatTTL); err != nil {
		c.log.Debug("fcm: heartbeat failed", "err", err)
		return
	}
	if err := c.rdb.SetEX(ctx, "fcm:worker:active", "1", heartbeatTTL); err != nil {
		c.log.Debug("fcm: heartbeat failed", "err", err)
	}
}

// ack detaches from the caller's ctx so a cancelled parent (graceful
// shutdown, sweep abort) doesn't leave a delivered push un-ack'd —
// which would surface as a duplicate FCM on next sweep.
func (c *Consumer) ack(id string) {
	ctx, cancel := context.WithTimeout(context.Background(), ackTimeout)
	defer cancel()
	if err := c.rdb.XAck(ctx, c.stream, c.group, id); err != nil {
		c.log.Warn("fcm xack failed", "id", id, "err", err)
	}
}

// FCMPayload is the wire shape Django writes onto the stream. Mirrors
// what the Django publisher will produce — kept here as the contract
// since the Go side reads it. Tokens are pre-resolved by Django from
// PushDevice rows at publication time so the consumer doesn't need
// a database lookup on the hot path.
type FCMPayload struct {
	EventID           string   `json:"event_id"`
	UserID            int64    `json:"user_id"`
	Tokens            []string `json:"tokens"`
	DeviceIDs         []int64  `json:"device_ids"`
	TokenFingerprints []string `json:"token_fingerprints"`
	// SessionIDs names, per device, the sign-in that registered it
	// (accounts_sign_in_session.id) when the push was queued.
	SessionIDs       []string `json:"session_ids"`
	Title            string   `json:"title"`
	Body             string   `json:"body"`
	AndroidChannelID string   `json:"android_channel_id,omitempty"`
	CollapseKey      string   `json:"collapse_key,omitempty"`
	// AndroidDataOnly marks a push Android renders itself from Data — the leg
	// reminder's answer buttons arrive this way. The send carries no
	// notification block, so the app's background handler receives it; iOS
	// still gets a visible alert built from Title and Body.
	AndroidDataOnly bool `json:"android_data_only,omitempty"`
	// APNSCategory names the iPhone action-button set the app registered
	// under that id (UNNotificationCategory); set only on a data-only push,
	// whose iOS alert carries it.
	APNSCategory string `json:"apns_category,omitempty"`
	// Data is the FCM `data` payload — opaque key/value pairs the app
	// uses for in-app routing (e.g. open the right chat thread).
	Data map[string]string `json:"data,omitempty"`
}

// decodePayload pulls the JSON `payload` field from the stream entry.
// Django writes a single `payload` field (matches the redis_bus shape);
// other fields like `event_id` are denormalised for cheap filtering.
func decodePayload(values map[string]any) (FCMPayload, error) {
	raw := stringField(values, "payload")
	if raw == "" {
		return FCMPayload{}, errors.New("missing payload field")
	}
	var p FCMPayload
	if err := json.Unmarshal([]byte(raw), &p); err != nil {
		return FCMPayload{}, fmt.Errorf("unmarshal: %w", err)
	}
	if len(p.Tokens) == 0 {
		return FCMPayload{}, errors.New("no tokens")
	}
	if p.UserID <= 0 {
		return FCMPayload{}, errors.New("invalid user_id")
	}
	if len(p.DeviceIDs) != len(p.Tokens) {
		return FCMPayload{}, errors.New("device_ids must align with tokens")
	}
	if len(p.TokenFingerprints) != len(p.Tokens) {
		return FCMPayload{}, errors.New("token_fingerprints must align with tokens")
	}
	if len(p.SessionIDs) != len(p.Tokens) {
		return FCMPayload{}, errors.New("session_ids must align with tokens")
	}
	if len(p.Tokens) > 500 {
		return FCMPayload{}, errors.New("token batch exceeds FCM multicast limit")
	}
	return p, nil
}

// retryAttempt reads the `attempt` field this worker sets on a re-enqueued
// partial retry. Django never writes it, so an original entry is attempt 0;
// an unreadable value is also treated as 0 rather than dropped.
func retryAttempt(values map[string]any) int {
	n, err := strconv.Atoi(stringField(values, "attempt"))
	if err != nil || n < 0 {
		return 0
	}
	return n
}

func stringField(values map[string]any, key string) string {
	v, ok := values[key]
	if !ok {
		return ""
	}
	s, ok := v.(string)
	if !ok {
		return ""
	}
	return s
}

// FCMSender is the seam between stream orchestration and Firebase Admin.
type FCMSender interface {
	Send(ctx context.Context, p FCMPayload) (SendResult, error)
}

type SendResult struct {
	SuccessfulDeviceIDs         []int64
	SuccessfulTokenFingerprints []string
	InvalidDeviceIDs            []int64
	InvalidTokenFingerprints    []string
	RetryTokenIndexes           []int
}

// stillBound narrows payload to the devices still bound to its recipient
// (see DeviceRegistry). It reports false when the registry cannot answer: the
// entry then stays in the PEL and the sweeper retries it, since sending
// without the check is exactly what it exists to prevent. A payload left with
// no tokens means none of its devices is the recipient's any more.
func (c *Consumer) stillBound(ctx context.Context, eventID string, p FCMPayload) (FCMPayload, bool) {
	bound, err := c.devices.StillBound(ctx, p)
	if err == nil && len(bound) != len(p.DeviceIDs) {
		err = fmt.Errorf("registry answered %d devices for %d", len(bound), len(p.DeviceIDs))
	}
	if err != nil {
		c.log.Warn("fcm: device check failed; leaving in PEL for sweep",
			"event_id", eventID, "err", err)
		return p, false
	}
	keep := make([]int, 0, len(bound))
	for index, ok := range bound {
		if ok {
			keep = append(keep, index)
		}
	}
	switch len(keep) {
	case len(p.Tokens):
		return p, true
	case 0:
		p.Tokens, p.DeviceIDs, p.TokenFingerprints, p.SessionIDs = nil, nil, nil, nil
		return p, true
	}
	narrowed, err := subsetPayload(p, keep)
	if err != nil {
		c.log.Warn("fcm: device check result unusable; leaving in PEL for sweep",
			"event_id", eventID, "err", err)
		return p, false
	}
	return narrowed, true
}

// subsetPayload is p with only the devices at indexes, in that order.
func subsetPayload(p FCMPayload, indexes []int) (FCMPayload, error) {
	subset := p
	subset.Tokens = make([]string, 0, len(indexes))
	subset.DeviceIDs = make([]int64, 0, len(indexes))
	subset.TokenFingerprints = make([]string, 0, len(indexes))
	subset.SessionIDs = make([]string, 0, len(indexes))
	seen := make(map[int]struct{}, len(indexes))
	for _, index := range indexes {
		if index < 0 || index >= len(p.Tokens) || index >= len(p.DeviceIDs) {
			return FCMPayload{}, fmt.Errorf("token index %d out of range", index)
		}
		if _, duplicate := seen[index]; duplicate {
			return FCMPayload{}, fmt.Errorf("duplicate token index %d", index)
		}
		seen[index] = struct{}{}
		subset.Tokens = append(subset.Tokens, p.Tokens[index])
		subset.DeviceIDs = append(subset.DeviceIDs, p.DeviceIDs[index])
		subset.TokenFingerprints = append(subset.TokenFingerprints, p.TokenFingerprints[index])
		subset.SessionIDs = append(subset.SessionIDs, p.SessionIDs[index])
	}
	if len(subset.Tokens) == 0 {
		return FCMPayload{}, errors.New("empty token subset")
	}
	return subset, nil
}

// LogOnlySender is a development/test sender for stream-flow exercises.
type LogOnlySender struct {
	Log *slog.Logger
}

func (s LogOnlySender) Send(_ context.Context, p FCMPayload) (SendResult, error) {
	log := s.Log
	if log == nil {
		log = slog.Default()
	}
	log.Info("fcm: would-send (stub)",
		"event_id", p.EventID,
		"user_id", p.UserID,
		"tokens", len(p.Tokens),
		"title", p.Title,
	)
	return SendResult{
		SuccessfulDeviceIDs:         append([]int64(nil), p.DeviceIDs...),
		SuccessfulTokenFingerprints: append([]string(nil), p.TokenFingerprints...),
	}, nil
}
