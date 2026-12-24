# Session Cookies, CSRF & Typed Axum RBAC Extractors

## 1. Cookie Security Attributes

| Attribute | Value | Why |
|---|---|---|
| **Name prefix** | `__Host-session` | Browser-enforced guarantee: must be `Secure`, `Path=/`, and must **not** set `Domain` (prevents sibling-subdomain cookie tossing). |
| **`HttpOnly`** | `true` | Blocks `document.cookie` access if an XSS bug occurs. |
| **`Secure`** | `true` | Never transmitted over cleartext HTTP (use a local-dev config toggle only on `localhost`). |
| **`SameSite`** | `Lax` (default) or `Strict` | Blocks cross-site state-changing `POST`/`PUT`/`DELETE` cookie transmission. |
| **`Max-Age`** | Short bounded TTL | Limits exposure window; rotate session ID on login and privilege elevation to prevent session fixation. |

### CSRF Boundary Reminder

- `SameSite=Lax` mitigates most cross-site `POST` CSRF, but does **not** protect `GET` routes—never mutate state on `GET`, `HEAD`, or `OPTIONS`.
- For browser-facing APIs using cookie auth, require `Content-Type: application/json` (which triggers CORS preflight) or a double-submit / synchronizer CSRF token checked with `subtle::ConstantTimeEq`.

---

## 2. Typed Axum Auth & RBAC Extractors (Fail-Closed)

Put authentication and role checks directly into `FromRequestParts` extractors so any handler declaring `RequireAdmin` is guaranteed by the compiler to have passed auth + role enforcement:

```rust
use std::sync::Arc;
use axum::{
    extract::{FromRef, FromRequestParts},
    http::{header, request::Parts, StatusCode},
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    Member,
    Admin,
}

#[derive(Debug, Clone)]
pub struct AuthenticatedUser {
    pub user_id: String,
    pub role: Role,
}

impl<S> FromRequestParts<S> for AuthenticatedUser
where
    Arc<JwtVerifier>: FromRef<S>,
    S: Send + Sync,
{
    type Rejection = StatusCode;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        let verifier = Arc::<JwtVerifier>::from_ref(state);
        let auth = parts
            .headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.strip_prefix("Bearer "))
            .ok_or(StatusCode::UNAUTHORIZED)?;

        let claims = verifier
            .verify(auth)
            .map_err(|_| StatusCode::UNAUTHORIZED)?;

        Ok(Self {
            user_id: claims.sub,
            role: claims.role,
        })
    }
}

/// Marker extractor that guarantees Role::Admin (401 if unauthenticated, 403 if not admin).
pub struct RequireAdmin(pub AuthenticatedUser);

impl<S> FromRequestParts<S> for RequireAdmin
where
    Arc<JwtVerifier>: FromRef<S>,
    S: Send + Sync,
{
    type Rejection = StatusCode;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        let user = AuthenticatedUser::from_request_parts(parts, state).await?;
        if user.role != Role::Admin {
            return Err(StatusCode::FORBIDDEN);
        }
        Ok(Self(user))
    }
}
```

### Object-Level Authorization (IDOR Prevention)

Role extractors prove *who* the caller is and their *role*, not whether they own a specific record. Always scope database queries by the authenticated principal (`WHERE order_id = $1 AND owner_id = $2`) unless the role explicitly grants cross-tenant/admin access.
