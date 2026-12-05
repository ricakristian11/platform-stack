package main

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func testHandler(token string) (http.Handler, *bytes.Buffer) {
	var logs bytes.Buffer
	log := slog.New(slog.NewJSONHandler(&logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
	return newHandler(config{apiToken: token}, log), &logs
}

func do(h http.Handler, method, path, auth string) *http.Response {
	req := httptest.NewRequest(method, path, nil)
	if auth != "" {
		req.Header.Set("Authorization", auth)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Result()
}

func TestHealth(t *testing.T) {
	h, _ := testHandler("")
	res := do(h, http.MethodGet, "/health", "")
	if res.StatusCode != http.StatusOK {
		t.Fatalf("GET /health = %d, want 200", res.StatusCode)
	}
	var body map[string]string
	if err := json.NewDecoder(res.Body).Decode(&body); err != nil || body["status"] != "ok" {
		t.Fatalf("unexpected body %v (err %v)", body, err)
	}
}

func TestRootReportsVersion(t *testing.T) {
	h, _ := testHandler("")
	res := do(h, http.MethodGet, "/", "")
	if res.StatusCode != http.StatusOK {
		t.Fatalf("GET / = %d, want 200", res.StatusCode)
	}
	var body map[string]string
	_ = json.NewDecoder(res.Body).Decode(&body)
	if body["service"] != "hbsvc" || body["version"] != version {
		t.Fatalf("unexpected body %v", body)
	}
}

func TestUnknownPathIs404(t *testing.T) {
	h, _ := testHandler("")
	if res := do(h, http.MethodGet, "/nope", ""); res.StatusCode != http.StatusNotFound {
		t.Fatalf("GET /nope = %d, want 404", res.StatusCode)
	}
}

func TestWrongMethodIsRejected(t *testing.T) {
	h, _ := testHandler("")
	if res := do(h, http.MethodPost, "/health", ""); res.StatusCode != http.StatusMethodNotAllowed {
		t.Fatalf("POST /health = %d, want 405", res.StatusCode)
	}
}

func TestAdminRequiresToken(t *testing.T) {
	const token = "correct-horse-battery-staple"

	cases := []struct {
		name       string
		configured string
		header     string
		want       int
	}{
		{"valid token", token, "Bearer " + token, http.StatusOK},
		{"no header", token, "", http.StatusUnauthorized},
		{"wrong token", token, "Bearer nope", http.StatusUnauthorized},
		{"token prefix only", token, "Bearer correct-horse", http.StatusUnauthorized},
		{"wrong scheme", token, "Basic " + token, http.StatusUnauthorized},
		{"token without scheme", token, token, http.StatusUnauthorized},
		// With no token configured the endpoint must be closed, and an empty
		// bearer value must not match the empty configured value.
		{"unconfigured, no header", "", "", http.StatusUnauthorized},
		{"unconfigured, empty bearer", "", "Bearer ", http.StatusUnauthorized},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			h, _ := testHandler(tc.configured)
			if res := do(h, http.MethodGet, "/admin/ping", tc.header); res.StatusCode != tc.want {
				t.Fatalf("status = %d, want %d", res.StatusCode, tc.want)
			}
		})
	}
}

func TestSecurityHeaders(t *testing.T) {
	h, _ := testHandler("")
	res := do(h, http.MethodGet, "/", "")
	want := map[string]string{
		"X-Content-Type-Options":  "nosniff",
		"X-Frame-Options":         "DENY",
		"Referrer-Policy":         "no-referrer",
		"Content-Security-Policy": "default-src 'none'",
		"Cache-Control":           "no-store",
	}
	for k, v := range want {
		if got := res.Header.Get(k); got != v {
			t.Errorf("%s = %q, want %q", k, got, v)
		}
	}
}

func TestLogsNeverContainTheToken(t *testing.T) {
	const token = "super-secret-value"
	h, logs := testHandler(token)

	do(h, http.MethodGet, "/admin/ping", "Bearer "+token)
	do(h, http.MethodGet, "/admin/ping", "Bearer wrong")

	out, _ := io.ReadAll(logs)
	if strings.Contains(string(out), token) {
		t.Fatalf("access log leaked the token: %s", out)
	}
	if !strings.Contains(string(out), `"path":"/admin/ping"`) {
		t.Fatalf("expected the request to be logged, got: %s", out)
	}
}

func TestLoadConfig(t *testing.T) {
	env := map[string]string{}
	get := func(k string) string { return env[k] }

	if c := loadConfig(get); c.port != "8080" || c.logLevel != slog.LevelInfo || c.apiToken != "" {
		t.Fatalf("unexpected defaults: %+v", c)
	}

	env = map[string]string{"PORT": "9000", "LOG_LEVEL": "DEBUG", "API_TOKEN": "x"}
	if c := loadConfig(get); c.port != "9000" || c.logLevel != slog.LevelDebug || c.apiToken != "x" {
		t.Fatalf("environment not applied: %+v", c)
	}
}
