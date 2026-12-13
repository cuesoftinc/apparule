package tagging

import (
	"context"
	"encoding/base64"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/anthropics/anthropic-sdk-go/v2/option"
)

// DefaultModel is the Claude model that reads the pictures (TAGGER_MODEL).
const DefaultModel = "claude-opus-5-5"

// maxPictureBytes is the largest picture the API accepts.
const maxPictureBytes = 5 << 20

// Claude reads pictures with the Anthropic API.
type Claude struct {
	client anthropic.Client
	model  string
}

// NewClaude returns a model that calls the API with apiKey; baseURL is only
// set by tests.
func NewClaude(apiKey, model, baseURL string, httpClient *http.Client) *Claude {
	if model == "" {
		model = DefaultModel
	}
	opts := []option.RequestOption{option.WithAPIKey(apiKey), option.WithMaxRetries(1), option.WithRequestTimeout(40 * time.Second)}
	if baseURL != "" {
		opts = append(opts, option.WithBaseURL(baseURL))
	}
	if httpClient != nil {
		opts = append(opts, option.WithHTTPClient(httpClient))
	}
	return &Claude{client: anthropic.NewClient(opts...), model: model}
}

// MediaType is the image type the API takes for data, or "" for any other.
func MediaType(data []byte) string {
	switch t := http.DetectContentType(data); t {
	case "image/jpeg", "image/png", "image/gif", "image/webp":
		return t
	}
	return ""
}

// Read sends the pictures and the prompt and returns the answer's text.
func (c *Claude) Read(ctx context.Context, prompt string, pictures []Picture) (string, error) {
	blocks := make([]anthropic.ContentBlockParamUnion, 0, len(pictures)+1)
	for _, p := range pictures {
		if len(p.Data) == 0 || len(p.Data) > maxPictureBytes || p.MediaType == "" {
			continue
		}
		blocks = append(blocks, anthropic.NewImageBlockBase64(p.MediaType, base64.StdEncoding.EncodeToString(p.Data)))
	}
	if len(blocks) == 0 {
		return "", errors.New("no picture the model can read")
	}
	blocks = append(blocks, anthropic.NewTextBlock(prompt))
	reply, err := c.client.Messages.New(ctx, anthropic.MessageNewParams{
		Model:     anthropic.Model(c.model),
		MaxTokens: 1024,
		Messages:  []anthropic.MessageParam{anthropic.NewUserMessage(blocks...)},
		OutputConfig: anthropic.OutputConfigParam{
			Effort: anthropic.OutputConfigEffortLow,
			Format: anthropic.JSONOutputFormatParam{Schema: Schema()},
		},
	})
	if err != nil {
		return "", err
	}
	var text strings.Builder
	for _, block := range reply.Content {
		if t, ok := block.AsAny().(anthropic.TextBlock); ok {
			text.WriteString(t.Text)
		}
	}
	return text.String(), nil
}
