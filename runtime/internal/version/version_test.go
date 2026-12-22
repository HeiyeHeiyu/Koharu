package version

import (
	"regexp"
	"strings"
	"testing"
)

func TestLineMatchesVersionContract(t *testing.T) {
	got := Line("koharu-runtime", Version)
	re := regexp.MustCompile(`^koharu-runtime [0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)? \(([0-9a-f]{7}|unknown), go[0-9]+\.[0-9]+(\.[0-9]+)?\)$`)
	if !re.MatchString(got) {
		t.Fatalf("version string %q does not match %q", got, re.String())
	}
}

func TestLineUsesProgramNameAndDefaults(t *testing.T) {
	got := Line("koharu-stub", "0.2.0-rc.1")
	if !strings.HasPrefix(got, "koharu-stub 0.2.0-rc.1 (") {
		t.Fatalf("got %q, want program and semver prefix", got)
	}
	if !strings.HasPrefix(Line("", "0.1.0"), DefaultProgram+" ") {
		t.Fatalf("empty program name should default to %s, got %q", DefaultProgram, Line("", "0.1.0"))
	}
}
