package middleware

import (
	"net/http"

	"onprem_release/internal/httpx"
	"onprem_release/internal/model"
)

// TASK A5 — authorization (roles).
//
// RequireRole lets a request through only if the user in the context
// (model.UserFromContext) has one of the allowed roles. Deny by default:
// no user in the context -> 401, wrong role -> 403.
// Test it with: go test ./internal/middleware -v
func RequireRole(roles ...string) func(http.Handler) http.Handler {
	allowed := make(map[string]struct{}, len(roles))
	for _, role := range roles {
		allowed[role] = struct{}{}
	}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			user, ok := model.UserFromContext(r.Context())
			if !ok {
				httpx.Error(w, http.StatusUnauthorized, "unauthorized")
				return
			}
			if _, ok := allowed[user.Role]; !ok {
				httpx.Error(w, http.StatusForbidden, "forbidden")
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}
