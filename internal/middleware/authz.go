package middleware

import (
	"net/http"

	"onprem_release/internal/httpx"
)

// TASK A5 — authorization (roles).
//
// RequireRole lets a request through only if the user in the context
// (model.UserFromContext) has one of the allowed roles. Deny by default:
// no user in the context -> 401, wrong role -> 403.
// Test it with: go test ./internal/middleware -v
func RequireRole(roles ...string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			httpx.NotImplemented(w, "task A5: RequireRole")
		})
	}
}
