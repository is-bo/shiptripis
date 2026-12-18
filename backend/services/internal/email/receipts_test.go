package email

import "testing"

func TestDjangoOwnedKindsNeverSendThroughTheStream(t *testing.T) {
	for _, kind := range []string{
		"email_verification",
		"password_reset",
		"admin_invitation",
		"recipient_delivery_code",
		"staff_alert",
	} {
		if !djangoOwnedKind(kind) {
			t.Errorf("%q must belong to Django's trusted send path", kind)
		}
	}
	for _, kind := range []string{"", "kyc_status", "protection_ending", "pickup_confirmed"} {
		if djangoOwnedKind(kind) {
			t.Errorf("%q must stay on the stream sender", kind)
		}
	}
}
