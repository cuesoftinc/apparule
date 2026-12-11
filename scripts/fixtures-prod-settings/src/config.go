package config

import "os"

var _ = []string{os.Getenv("API_URL"), os.Getenv("PAYSTACK_PUBLIC_KEY"), os.Getenv("PAYSTACK_SECRET_KEY"), os.Getenv("STAGING_ONLY_MODE")}
