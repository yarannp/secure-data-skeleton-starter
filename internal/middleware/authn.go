// TASK A4, A5, A6 — authentication, authorization and accounting middleware. YOURS.
package middleware

import (
	"net/http"

	"onprem_release/internal/httpx"
	"onprem_release/internal/store"
)

// TASK A4 — AuthN.
//
// Read "Authorization: Bearer <token>", validate it with auth.ValidateToken, make sure
// the user STILL EXISTS (s.GetUserByID), put a model.UserContext into the request
// context (model.ContextWithUser), then call next. On any problem answer 401 with a
// generic message. The role must come from the database, not from the token.
//
// Accounting hook: after the user is VERIFIED, fill the audit info of the request so the
// Audit middleware can log who it was:
//   if info := model.AuditInfoFromContext(ctx); info != nil { id := user.ID; info.UserID = &id; info.Username = user.Username }
// Never copy a username from an unverified token into the log.
func AuthN(s *store.Store) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			httpx.NotImplemented(w, "task A4: AuthN")
		})
	}
}
