// Command koharu-runtime 是 Koharu v3 的本地运行时进程入口。
package main

import (
	"os"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/app"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/server"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/version"
)

func main() {
	os.Exit(app.Run(app.Options{
		Program: version.DefaultProgram,
		Version: version.Version,
		Adapter: server.UnavailableAdapter{},
		Args:    os.Args[1:],
		Getenv:  os.Getenv,
		Stdin:   os.Stdin,
		Stdout:  os.Stdout,
		Stderr:  os.Stderr,
	}))
}
