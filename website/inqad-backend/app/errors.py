"""Uniform error body: {"code": "...", "message": "...", "errors": [...]}.
`message` is what the website reads (data.message); `detail` is kept for FastAPI-style clients."""
from typing import Any, Optional

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException


class ApiError(Exception):
    def __init__(self, status: int, code: str, message: str, extra: Optional[dict] = None):
        self.status, self.code, self.message, self.extra = status, code, message, extra or {}


def body(code: str, message: str, **extra: Any) -> dict:
    return {"code": code, "message": message, "detail": message, **extra}


def install_handlers(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api(_: Request, e: ApiError):
        return JSONResponse(body(e.code, e.message, **e.extra), status_code=e.status)

    @app.exception_handler(StarletteHTTPException)
    async def _http(_: Request, e: StarletteHTTPException):
        msg = e.detail if isinstance(e.detail, str) else "Request failed"
        return JSONResponse(body(f"http_{e.status_code}", msg), status_code=e.status_code, headers=getattr(e, "headers", None))

    @app.exception_handler(RequestValidationError)
    async def _val(_: Request, e: RequestValidationError):
        errs = [{"field": ".".join(str(p) for p in x["loc"] if p not in ("body", "query", "path")),
                 "message": x["msg"]} for x in e.errors()]
        first = errs[0] if errs else {"field": "", "message": "Invalid request"}
        msg = f'{first["field"]}: {first["message"]}' if first["field"] else first["message"]
        return JSONResponse(body("validation_error", msg, errors=errs), status_code=422)

    @app.exception_handler(Exception)
    async def _unhandled(_: Request, e: Exception):  # never leak internals (or medical data) in errors
        import logging
        logging.getLogger("inqad").exception("unhandled error: %s", type(e).__name__)
        return JSONResponse(body("server_error", "Internal server error"), status_code=500)
