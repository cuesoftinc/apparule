package proof

import (
	"encoding/binary"
	"errors"
	"fmt"
)

// A decoder for the small CBOR subset App Attest objects use: unsigned and
// negative integers, byte and text strings, arrays and maps with text keys.
// Tags are skipped, floats and indefinite lengths are refused.

const (
	maxCBORDepth = 8
	maxCBORItems = 64
)

var errCBOR = errors.New("malformed cbor")

type cborDecoder struct {
	b []byte
}

// decodeCBORMap reads b as one CBOR map with text keys and no trailing data.
func decodeCBORMap(b []byte) (map[string]any, error) {
	d := &cborDecoder{b: b}
	v, err := d.value(0)
	if err != nil {
		return nil, err
	}
	if len(d.b) != 0 {
		return nil, fmt.Errorf("%w: trailing data", errCBOR)
	}
	m, ok := v.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("%w: not a map", errCBOR)
	}
	return m, nil
}

func (d *cborDecoder) head() (major byte, arg uint64, err error) {
	if len(d.b) == 0 {
		return 0, 0, fmt.Errorf("%w: truncated", errCBOR)
	}
	first := d.b[0]
	major, info := first>>5, first&0x1f
	d.b = d.b[1:]
	var size int
	switch {
	case info < 24:
		return major, uint64(info), nil
	case info == 24:
		size = 1
	case info == 25:
		size = 2
	case info == 26:
		size = 4
	case info == 27:
		size = 8
	default:
		return 0, 0, fmt.Errorf("%w: indefinite length", errCBOR)
	}
	if len(d.b) < size {
		return 0, 0, fmt.Errorf("%w: truncated", errCBOR)
	}
	switch size {
	case 1:
		arg = uint64(d.b[0])
	case 2:
		arg = uint64(binary.BigEndian.Uint16(d.b))
	case 4:
		arg = uint64(binary.BigEndian.Uint32(d.b))
	case 8:
		arg = binary.BigEndian.Uint64(d.b)
	}
	d.b = d.b[size:]
	return major, arg, nil
}

func (d *cborDecoder) value(depth int) (any, error) {
	if depth > maxCBORDepth {
		return nil, fmt.Errorf("%w: too deep", errCBOR)
	}
	major, arg, err := d.head()
	if err != nil {
		return nil, err
	}
	switch major {
	case 0:
		return arg, nil
	case 1:
		if arg > 1<<62 {
			return nil, fmt.Errorf("%w: integer", errCBOR)
		}
		return -1 - int64(arg), nil
	case 2, 3:
		if arg > uint64(len(d.b)) {
			return nil, fmt.Errorf("%w: truncated", errCBOR)
		}
		raw := d.b[:arg]
		d.b = d.b[arg:]
		if major == 3 {
			return string(raw), nil
		}
		return append([]byte(nil), raw...), nil
	case 4:
		if arg > maxCBORItems {
			return nil, fmt.Errorf("%w: array too long", errCBOR)
		}
		out := make([]any, 0, arg)
		for range arg {
			v, err := d.value(depth + 1)
			if err != nil {
				return nil, err
			}
			out = append(out, v)
		}
		return out, nil
	case 5:
		if arg > maxCBORItems {
			return nil, fmt.Errorf("%w: map too long", errCBOR)
		}
		out := make(map[string]any, arg)
		for range arg {
			k, err := d.value(depth + 1)
			if err != nil {
				return nil, err
			}
			key, ok := k.(string)
			if !ok {
				return nil, fmt.Errorf("%w: non-text map key", errCBOR)
			}
			if _, dup := out[key]; dup {
				return nil, fmt.Errorf("%w: duplicate map key", errCBOR)
			}
			v, err := d.value(depth + 1)
			if err != nil {
				return nil, err
			}
			out[key] = v
		}
		return out, nil
	case 6:
		return d.value(depth + 1)
	}
	return nil, fmt.Errorf("%w: unsupported type", errCBOR)
}
