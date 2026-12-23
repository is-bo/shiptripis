// Package chat implements the WS relay for chat.message.new and
// adjacent channels. V1 is a stateless relay — Django owns persistence
// via chat_message (Claude A scope), publishes after commit, this
// service fans the event to the recipient's local WS.
//
// Why not reuse notification's Hub directly? Same shape, separate
// lifecycle. Importing notification.Hub would entangle a chat pod
// shutdown with notification's presence loop and complicate the
// CLAUDE.md §3 connection-pool budget (chat would inherit notif's
// import surface). Mirroring the small struct is cheaper than the
// abstraction tax. If a third service emerges with the same pattern,
// then extract pkg/wshub.
package chat

import (
	"sync"

	"shiptrip/pkg/wsproto"
)

// Hub tracks every WS connection owned by *this* pod, keyed by user_id.
// Multi-device users (phone + tablet) get a set of sockets per user;
// Send fans to all of them. Cross-pod fan-out is Redis pub/sub — every
// pod subscribes, every pod calls Hub.Send, only the pod holding the
// socket actually writes.
type Hub struct {
	mu sync.RWMutex
	// The value is the socket's place in the order of registration.
	conns map[int64]map[*wsproto.Conn]uint64
	// sockets and connects feed the periodic ws_stats log line: live
	// sockets now, and every registration since boot (a reconnect storm
	// shows up as connects climbing while sockets stays flat).
	sockets  int
	connects uint64
}

func NewHub() *Hub {
	return &Hub{conns: make(map[int64]map[*wsproto.Conn]uint64)}
}

// Register adds a connection. Safe to call from the WS handler goroutine.
// When that puts the user over wsproto.MaxConnsPerUser, their oldest one is
// removed and returned for the caller to close.
func (h *Hub) Register(c *wsproto.Conn) (oldest *wsproto.Conn) {
	h.mu.Lock()
	defer h.mu.Unlock()
	set, ok := h.conns[c.UserID]
	if !ok {
		set = make(map[*wsproto.Conn]uint64, 1)
		h.conns[c.UserID] = set
	}
	if _, dup := set[c]; dup {
		return nil
	}
	h.sockets++
	h.connects++
	set[c] = h.connects
	if len(set) <= wsproto.MaxConnsPerUser {
		return nil
	}
	oldest = c
	for other, order := range set {
		if order < set[oldest] {
			oldest = other
		}
	}
	delete(set, oldest)
	h.sockets--
	return oldest
}

// Unregister removes a connection. Idempotent.
func (h *Hub) Unregister(c *wsproto.Conn) {
	h.mu.Lock()
	defer h.mu.Unlock()
	set, ok := h.conns[c.UserID]
	if !ok {
		return
	}
	if _, present := set[c]; present {
		h.sockets--
	}
	delete(set, c)
	if len(set) == 0 {
		delete(h.conns, c.UserID)
	}
}

// Stats reports live sockets, distinct connected users, and total
// registrations since the process started.
func (h *Hub) Stats() (sockets, users int, connects uint64) {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return h.sockets, len(h.conns), h.connects
}

// Send fans an envelope to every socket this pod holds for userID.
// Returns the number of sockets the envelope was queued to. Callers use
// this to decide whether the user is locally present (vs another pod or
// offline entirely).
//
// Sending is non-blocking. A socket whose buffer is full drops the
// envelope, is disconnected, and is not counted, so no delivery receipt
// claims a message that never left.
func (h *Hub) Send(userID int64, env wsproto.Envelope) int {
	h.mu.RLock()
	set := h.conns[userID]
	conns := make([]*wsproto.Conn, 0, len(set))
	for c := range set {
		conns = append(conns, c)
	}
	h.mu.RUnlock()

	queued := 0
	for _, c := range conns {
		if c.Send(env) {
			queued++
		}
	}
	return queued
}
