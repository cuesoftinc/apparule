package tracerlog

import "testing"

func TestInstallNeverPanicsWithoutConfig(t *testing.T) {
	t.Setenv("LOG_LEVEL", "")
	Install()
}
