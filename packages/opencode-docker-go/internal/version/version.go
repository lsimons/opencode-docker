// Package version reports the ocd launcher version.
package version

// Version is the launcher version. Release builds override it with
// -ldflags "-X github.com/lsimons/opencode-docker/packages/opencode-docker-go/internal/version.Version=...".
var Version = "0.0.0-dev"

// String returns the human-readable version line printed by `ocd version`.
func String() string {
	return "ocd " + Version
}
