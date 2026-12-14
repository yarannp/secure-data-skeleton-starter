package middleware

import (
	"context"
	"log"
	"net/http"

	"onprem_release/internal/httpx"
	"onprem_release/internal/model"
	"onprem_release/internal/store"
)

func truncateString(s string, maxChars int) string {
	runes := []rune(s)
	if len(runes) <= maxChars {
		return s
	}
	return string(runes[:maxChars])
}

// TASK A6 — accounting.
//
// Audit is the OUTERMOST middleware of a route, so it also records denied requests
// (401, 403) and login attempts (including 429).
//  1. create `info := &model.AuditInfo{}` and put it into the request context
//     (model.ContextWithAuditInfo) BEFORE calling next; AuthN and Login fill it in
//  2. wrap the ResponseWriter with httpx.NewStatusRecorder to learn the status code
//  3. after next has run, write one row with s.InsertAuditLog: user id and username
//     from info (empty when unknown), method, path, query, status code,
//     httpx.ClientIP(r) and the user agent. If writing fails, log it and carry on.
// Use context.WithoutCancel(r.Context()) so a client that disconnects does not lose the entry.
// audit_logs.username is VARCHAR(50): cut a longer attempted username to 50 characters,
// otherwise the INSERT fails and an attacker's login attempt disappears from the log.
// Never store a password or a token.
func Audit(s *store.Store) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			info := &model.AuditInfo{}
			ctx := model.ContextWithAuditInfo(r.Context(), info)
			rec := httpx.NewStatusRecorder(w)

			next.ServeHTTP(rec, r.WithContext(ctx))

			entry := model.AuditLog{
				UserID:     info.UserID,
				Username:   truncateString(info.Username, 50),
				Method:     r.Method,
				Path:       r.URL.Path,
				Query:      r.URL.RawQuery,
				StatusCode: rec.Status,
				IPAddress:  truncateString(httpx.ClientIP(r), 50),
				UserAgent:  r.UserAgent(),
			}
			if err := s.InsertAuditLog(context.WithoutCancel(r.Context()), entry); err != nil {
				log.Printf("audit log write failed: %v", err)
			}
		})
	}
}
