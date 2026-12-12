from fastapi import APIRouter, Depends
from sqlalchemy import text
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import NewsArticle

router = APIRouter(tags=["Public"])


@router.get("/news", summary="Articles for the landing page (website expects an array)")
def news(db: Session = Depends(get_db)):
    rows = db.query(NewsArticle).order_by(NewsArticle.published_at.desc()).limit(30).all()
    return [{"id": str(n.id), "title": n.title, "description": n.description, "category": n.category, "image": n.image or "",
             "source": n.source or "", "url": n.url or "", "date": n.published_at.date().isoformat()} for n in rows]


@router.get("/health", summary="Liveness + database check")
def health(db: Session = Depends(get_db)):
    db.execute(text("SELECT 1"))
    return {"status": "ok"}
