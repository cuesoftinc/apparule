// Package contract embeds the Kafka message JSON Schemas so api/common
// validates what it produces and consumes against the same files the other
// services copy in at build time.
package contract

import "embed"

// Schemas holds every *.schema.json and the examples used by tests.
//
//go:embed *.schema.json examples/*.json
var Schemas embed.FS

// Currency holds the canonical currency table and the golden formatting
// cases every platform's money formatter is tested against (ruling C60).
//
//go:embed currency/currencies.json currency/golden.json
var Currency embed.FS

// Messages is the server's text catalog in the five interface languages: the notification, push and email texts every
// service writes in the recipient's language. api/commerce reads the same file (notify/i18n.py).
//
//go:embed i18n/messages.json
var Messages embed.FS
