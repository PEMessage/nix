// Command nat-derper is a NAT-traversing Tailscale DERP relay supervisor.
package main

import (
	"os"
)

func main() {
	os.Exit(Run(os.Args[1:]))
}
