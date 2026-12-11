package service

import (
	"encoding/json"
	"os"
	"testing"
)

func TestEveryContractQCCodeHasItsOwnRetakeCopy(t *testing.T) {
	raw, err := os.ReadFile("../../contract/defs.schema.json")
	if err != nil {
		t.Fatal(err)
	}
	var schema struct {
		Defs struct {
			QCCode struct {
				Enum []string `json:"enum"`
			} `json:"qc_code"`
		} `json:"$defs"`
	}
	if err := json.Unmarshal(raw, &schema); err != nil {
		t.Fatal(err)
	}
	codes := schema.Defs.QCCode.Enum
	if len(codes) != 14 {
		t.Fatalf("the contract lists %d QC codes, the tests count 14: %v", len(codes), codes)
	}
	for _, code := range codes {
		if qcCopy(code, "front") == "Retake the photo" {
			t.Errorf("%s has no retake copy of its own", code)
		}
	}
}
