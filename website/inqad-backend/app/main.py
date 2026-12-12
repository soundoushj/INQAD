import logging

from fastapi import FastAPI, Request
from fastapi.encoders import jsonable_encoder
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .config import get_settings
from .errors import body, install_handlers
from .routers import admin, auth, me, mesh, organization, public
from .services.owned import Conflict

API_PREFIX = "/api/v1"


def create_app() -> FastAPI:
    s = get_settings()
    logging.basicConfig(level=logging.INFO)
    app = FastAPI(title="INQAD API", version="1.0.0",
                  description="Backend for the INQAD website, APC admin dashboard and Flutter app (incl. offline sync).",
                  docs_url=None if s.is_production else "/docs", redoc_url=None if s.is_production else "/redoc",
                  openapi_url=f"{API_PREFIX}/openapi.json")
    app.add_middleware(CORSMiddleware, allow_origins=s.cors_list, allow_credentials=True,
                       allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"], allow_headers=["Authorization", "Content-Type"])

    @app.middleware("http")
    async def security_headers(request: Request, call_next):
        resp = await call_next(request)
        resp.headers.setdefault("Cache-Control", "no-store")  # personal and medical data must never be cached
        resp.headers.setdefault("X-Content-Type-Options", "nosniff")
        resp.headers.setdefault("Referrer-Policy", "no-referrer")
        return resp

    install_handlers(app)

    @app.exception_handler(Conflict)
    async def conflict(_: Request, e: Conflict):
        return JSONResponse(body("version_conflict", "The record was changed on the server. Merge and retry.",
                                 current=jsonable_encoder(e.current)), status_code=409)

    for r in (auth.router, me.router, mesh.router, organization.router, admin.router, public.router):
        app.include_router(r, prefix=API_PREFIX)
    return app


app = create_app()
