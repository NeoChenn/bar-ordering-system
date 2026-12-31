"""Server-side authorisation for staff and admin endpoints."""
from collections.abc import Callable

from fastapi import Header, HTTPException

from database import supabase


def require_role(*allowed_roles: str) -> Callable[..., None]:
    """
    Build a FastAPI dependency that only lets the given roles through.

    SECURITY: hiding a page in React protects nothing, because anyone can call
    the API directly. Every non-public endpoint must depend on this.

    The role is read from app_metadata, which only the service role (or the
    Supabase dashboard) can write. user_metadata is editable by the user
    themselves, so it must never be used for permissions.
    """

    # A plain def (not async) so FastAPI runs this blocking network call in a
    # thread pool instead of stalling the event loop.
    def check_role(authorization: str = Header(default="")) -> None:
        """Verify the bearer token with Supabase and check the user's role."""
        scheme, _, token = authorization.partition(" ")
        if scheme.lower() != "bearer" or not token:
            raise HTTPException(status_code=401, detail="Not logged in")

        try:
            user = supabase.auth.get_user(token).user
        except Exception:
            # Fail closed: any verification problem means no access.
            raise HTTPException(status_code=401, detail="Invalid or expired session")

        if user.app_metadata.get("role") not in allowed_roles:
            raise HTTPException(status_code=403, detail="Not allowed")

    return check_role


# Admins can do everything staff can; staff cannot do admin actions.
require_staff = require_role("staff", "admin")
require_admin = require_role("admin")
