package notification

import (
	"testing"

	"shiptrip/pkg/wsproto"
)

func TestHubStatsCountSocketsUsersAndConnects(t *testing.T) {
	h := NewHub()
	phone, tablet, other := &wsproto.Conn{UserID: 1}, &wsproto.Conn{UserID: 1}, &wsproto.Conn{UserID: 2}
	h.Register(phone)
	h.Register(tablet)
	h.Register(other)
	h.Register(phone) // a repeated Register is not a new connection

	if sockets, users, connects := h.Stats(); sockets != 3 || users != 2 || connects != 3 {
		t.Fatalf("Stats() = %d sockets, %d users, %d connects; want 3, 2, 3", sockets, users, connects)
	}

	h.Unregister(phone)
	h.Unregister(phone) // idempotent
	h.Unregister(other)
	if sockets, users, connects := h.Stats(); sockets != 1 || users != 1 || connects != 3 {
		t.Fatalf("after disconnects Stats() = %d, %d, %d; want 1, 1, 3", sockets, users, connects)
	}
}

func TestHubReplacesTheOldestSocketOverTheLimit(t *testing.T) {
	h := NewHub()
	first := &wsproto.Conn{UserID: 1}
	h.Register(first)
	h.Register(&wsproto.Conn{UserID: 2})
	for range wsproto.MaxConnsPerUser - 1 {
		if got := h.Register(&wsproto.Conn{UserID: 1}); got != nil {
			t.Fatal("a socket under the limit replaced another")
		}
	}
	if got := h.Register(&wsproto.Conn{UserID: 1}); got != first {
		t.Fatalf("Register returned %p, want the oldest socket %p", got, first)
	}
	h.Unregister(first) // its handler still does, once the socket closes
	if sockets, users, _ := h.Stats(); sockets != wsproto.MaxConnsPerUser+1 || users != 2 {
		t.Fatalf("Stats() = %d sockets, %d users; want %d, 2", sockets, users, wsproto.MaxConnsPerUser+1)
	}
}
