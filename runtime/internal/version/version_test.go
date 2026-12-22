package version

import (
	"regexp"
	"strings"
	"testing"
)

func TestProtocolIsOne(t *testing.T) {
	if Protocol != 1 {
		t.Fatalf("Protocol = %d, want 1", Protocol)
	}
}

func TestStringMatchesVersionContract(t *testing.T) {
	got := String("koharu-runtime")
	re := regexp.MustCompile(`^koharu-runtime [0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)? \(([0-9a-f]{7}|unknown), go[0-9]+\.[0-9]+(\.[0-9]+)?\)$`)
	if !re.MatchString(got) {
		t.Fatalf("version string %q does not match %q", got, re.String())
	}
}

func TestStringUsesProgramNameAndDefaults(t *testing.T) {
	got := String("koharu-stub")
	if !strings.HasPrefix(got, "koharu-stub ") {
		t.Fatalf("got %q, want prefix koharu-stub", got)
	}
	if !strings.HasPrefix(String(""), "koharu-runtime ") {
		t.Fatalf("empty program name should default to koharu-runtime, got %q", String(""))
	}
}
