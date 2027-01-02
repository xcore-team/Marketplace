import os
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from xcore import Xcore

from middleware.upload_size import UploadSizeLimitMiddleware

xcore = Xcore(config_path="integration.yaml")


@asynccontextmanager
async def lifespan(app: FastAPI):
    await xcore.boot(app)
    yield
    await xcore.shutdown()


app = FastAPI(
    **xcore.fastapi,
    lifespan=lifespan,

)

# Ajouté avant CORS pour que la réponse 413 porte aussi les en-têtes CORS.
app.add_middleware(UploadSizeLimitMiddleware)

# xcoreruntime >=2.6 parse `cors:` dans integration.yaml mais n'installe plus
# CORSMiddleware — sans lui, le preflight OPTIONS des appels cross-origin
# (admin Next.js :3001 → API :8000) renvoyait 405.
# Origines = dev local + domaines de prod (mirroir de integration.yaml cors:).
# CORS_EXTRA_ORIGINS (csv) permet d'ajouter le domaine du déploiement
# (ex. https://admin.mondomaine.com sur Dokploy) sans rebuild du code.
_cors_origins = [
    "http://localhost:3000",
    "http://localhost:3001",
    "http://localhost:5173",
    "http://127.0.0.1:3001",
    "https://xcorehub.dev",
    "https://app.xcorehub.dev",
    "https://marketplace.xcorehub.dev",
]
_extra = os.environ.get("CORS_EXTRA_ORIGINS", "")
_cors_origins += [o.strip() for o in _extra.split(",") if o.strip()]

app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
async def health():
    return {"status": "ok"}
