"""Firecrawl HTTP client for live web search + page scraping of nutrition facts."""

import re
from dataclasses import dataclass

import httpx

from app.integrations.common import IntegrationError

_NUTRITION_RE = re.compile(
    r"besin\s*değer|enerji|kalori|kcal|protein|karbonhidrat|yağ|nutrition\s*facts|per\s*100|100\s*(?:g|ml)",
    re.IGNORECASE,
)
_BLANK_LINES_RE = re.compile(r"\n{3,}")


@dataclass(frozen=True)
class FirecrawlResult:
    title: str
    url: str
    description: str
    excerpt: str


def _extract_nutrition_excerpt(markdown: str, max_chars: int = 2400) -> str:
    """Keep the slice surrounding nutrition keywords so tables partway down a page stay intact."""
    text = _BLANK_LINES_RE.sub("\n\n", (markdown or "").strip())
    if len(text) <= max_chars:
        return text
    match = _NUTRITION_RE.search(text)
    if match is None:
        return text[:max_chars]
    start = max(0, match.start() - 300)
    end = start + max_chars
    if end > len(text):
        end = len(text)
        start = max(0, end - max_chars)
    return text[start:end]


class FirecrawlClient:
    def __init__(
        self,
        api_key: str,
        base_url: str = "https://api.firecrawl.dev",
        timeout: float = 20.0,
        transport: httpx.BaseTransport | None = None,
    ) -> None:
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self._transport = transport

    def search(self, query: str, *, limit: int = 3, scrape: bool = True) -> list[FirecrawlResult]:
        """Search the web via Firecrawl POST /v1/search and optionally scrape markdown."""
        cleaned = query.strip()
        if not cleaned:
            return []
        payload: dict = {
            "query": cleaned,
            "limit": max(1, min(int(limit), 5)),
        }
        if scrape:
            payload["scrapeOptions"] = {
                "formats": ["markdown"],
                "onlyMainContent": True,
            }
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
        }
        try:
            with httpx.Client(timeout=self.timeout, transport=self._transport) as client:
                response = client.post(f"{self.base_url}/v1/search", headers=headers, json=payload)
        except httpx.HTTPError as exc:
            raise IntegrationError(f"Firecrawl request failed: {type(exc).__name__}") from exc

        if response.is_error:
            detail = ""
            try:
                body = response.json()
                detail = str(body.get("error") or body.get("message") or "")
            except ValueError:
                detail = response.text[:200]
            raise IntegrationError(f"Firecrawl HTTP {response.status_code}: {detail or 'request error'}")

        try:
            data_body = response.json()
        except ValueError as exc:
            raise IntegrationError("Firecrawl returned invalid JSON") from exc

        raw_data = data_body.get("data")
        if isinstance(raw_data, list):
            items = raw_data
        elif isinstance(raw_data, dict):
            web_items = raw_data.get("web")
            items = web_items if isinstance(web_items, list) else []
        else:
            items = []

        results: list[FirecrawlResult] = []
        for item in items:
            if not isinstance(item, dict):
                continue
            title = str(item.get("title") or "").strip()
            url = str(item.get("url") or "").strip()
            description = str(item.get("description") or "").strip()
            markdown = str(item.get("markdown") or "").strip()
            results.append(
                FirecrawlResult(
                    title=title,
                    url=url,
                    description=description,
                    excerpt=_extract_nutrition_excerpt(markdown or description),
                )
            )
        return results
