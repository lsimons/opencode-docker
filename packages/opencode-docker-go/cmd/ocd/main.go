// Command ocd launches OpenCode in a hardened Docker sandbox.
//
// This is the project skeleton: only `ocd version` exists. The design is
// in docs/strategy.md and docs/spec.
package main

import (
	"fmt"
	"io"
	"os"

	"github.com/lsimons/opencode-docker/packages/opencode-docker-go/internal/version"
)

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	if len(args) == 1 && args[0] == "version" {
		fmt.Fprintln(stdout, version.String())
		return 0
	}
	fmt.Fprintln(stderr, "usage: ocd version")
	return 2
}
