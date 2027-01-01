package version

import "testing"

// Placeholder test from project setup. Replace with real tests as the
// launcher grows (see docs/spec).
func TestString(t *testing.T) {
	t.Parallel()

	if got, want := String(), "ocd "+Version; got != want {
		t.Errorf("String() = %q, want %q", got, want)
	}
}
