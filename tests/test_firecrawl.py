"""Firecrawl client, branded nutrition resolution pipeline, and search_web_nutrition tool tests."""

import json
from types import SimpleNamespace

import httpx
import pytest

from app.config import Settings
from app.integrations.common import IntegrationError
from app.integrations.firecrawl import FirecrawlClient, FirecrawlResult, _extract_nutrition_excerpt
from app.integrations.service import Integrations
from app.nutrition import MealItemQuery, resolve_items
from app.rag.generator import LLMReply, LLMUsage
from app.rag.tools import build_ask_tools


def test_extract_nutrition_excerpt_focuses_around_table():
    padding_before = "Uzun ürün açıklaması ve pazarlama metni. " * 60  # > 2000 chars
    table = "\n\n## Besin Değerleri (100 ml)\nEnerji: 68 kcal\nProtein: 10g\nKarbonhidrat: 5g\nYağ: 0.8g\n"
    padding_after = "Diğer kargo bilgileri. " * 60
    excerpt = _extract_nutrition_excerpt(padding_before + table + padding_after, max_chars=2400)
    assert len(excerpt) <= 2400
    assert "Besin Değerleri" in excerpt
    assert "Protein: 10g" in excerpt


def test_firecrawl_search_v1_list_and_request_shape():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["auth"] = request.headers.get("Authorization")
        seen["url"] = str(request.url)
        seen["body"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={
                "success": True,
                "data": [
                    {
                        "title": "Pınar Protein Süt 500 ml",
                        "url": "https://example.com/pinar",
                        "description": "Yüksek proteinli süt",
                        "markdown": "# Pınar Protein Süt\n100 ml için Enerji 68 kcal, Protein 10g, Yağ 0.8g",
                    }
                ],
            },
        )

    client = FirecrawlClient("fc-test-key", transport=httpx.MockTransport(handler))
    results = client.search("Pınar Protein Süt besin değerleri", limit=3, scrape=True)

    assert seen["auth"] == "Bearer fc-test-key"
    assert seen["url"] == "https://api.firecrawl.dev/v1/search"
    assert seen["body"] == {
        "query": "Pınar Protein Süt besin değerleri",
        "limit": 3,
        "scrapeOptions": {"formats": ["markdown"], "onlyMainContent": True},
    }
    assert len(results) == 1
    assert results[0].title == "Pınar Protein Süt 500 ml"
    assert "Protein 10g" in results[0].excerpt


def test_firecrawl_search_accepts_v2_web_dict_shape():
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "success": True,
                "data": {
                    "web": [
                        {
                            "title": "Ülker Probis",
                            "url": "https://example.com/probis",
                            "description": "Bisküvi",
                            "markdown": "100g enerji 490 kcal, protein 10g",
                        }
                    ]
                },
            },
        )

    client = FirecrawlClient("fc-test-key", transport=httpx.MockTransport(handler))
    results = client.search("Ülker Probis", limit=99, scrape=False)
    assert len(results) == 1
    assert results[0].title == "Ülker Probis"


def test_firecrawl_http_error_raises_integration_error():
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"error": "Invalid API key"})

    client = FirecrawlClient("bad-key", transport=httpx.MockTransport(handler))
    with pytest.raises(IntegrationError, match="HTTP 401"):
        client.search("test product")


class _FakeFatSecretMismatch:
    def search_foods(self, token, secret, query, max_results=5):
        return [
            SimpleNamespace(
                name="Whole Milk",
                brand="Generic US",
                description="Per 100g - Calories: 61kcal | Fat: 3.3g | Carbs: 4.8g | Protein: 3.2g",
            )
        ]


class _FakeFirecrawl:
    def __init__(self, results):
        self.results = results
        self.queries = []

    def search(self, query, *, limit=3, scrape=True):
        self.queries.append(query)
        return self.results


class _WebAwareCoach:
    def __init__(self, web_payload, est_payload=None):
        self.web_payload = web_payload
        self.est_payload = est_payload or {"foods": []}
        self.schemas = []

    def complete(self, stable, history, volatile, **kwargs):
        schema_name = kwargs.get("schema_name")
        self.schemas.append(schema_name)
        if schema_name == "web_food_nutrition":
            return LLMReply(text=json.dumps(self.web_payload), usage=LLMUsage.zero("fake"))
        return LLMReply(text=json.dumps(self.est_payload), usage=LLMUsage.zero("fake"))


def test_resolve_items_uses_firecrawl_and_skips_loose_fatsecret_mismatch():
    fc = _FakeFirecrawl(
        [
            FirecrawlResult(
                title="Pınar Protein Süt",
                url="https://example.com/pinar",
                description="100ml: 68 kcal, 10g protein",
                excerpt="Besin değerleri 100ml: 68 kcal, protein 10g, karbonhidrat 5g, yağ 0.8g, lif 0g",
            )
        ]
    )
    coach = _WebAwareCoach(
        web_payload={
            "foods": [
                {
                    "name": "Pınar Protein Süt",
                    "found_in_source": True,
                    "kcal_per_100g": 68,
                    "protein_g_per_100g": 10,
                    "carbs_g_per_100g": 5,
                    "fat_g_per_100g": 0.8,
                    "fiber_g_per_100g": 0,
                }
            ]
        }
    )

    out = resolve_items(
        [MealItemQuery("Pınar Protein Süt", 500)],
        fatsecret=_FakeFatSecretMismatch(),
        firecrawl=fc,
        coach=coach,
    )
    assert len(out) == 1
    assert out[0].source == "web"
    assert out[0].kcal == pytest.approx(340.0)
    assert out[0].protein_g == pytest.approx(50.0)
    assert coach.schemas == ["web_food_nutrition"]
    assert "Pınar Protein Süt" in fc.queries[0]


def test_resolve_items_falls_back_to_estimate_when_web_has_no_values():
    fc = _FakeFirecrawl(
        [FirecrawlResult(title="Blog", url="https://example.com", description="No table", excerpt="Tasty drink")]
    )
    coach = _WebAwareCoach(
        web_payload={
            "foods": [
                {
                    "name": "Ev Yapımı Smoothie",
                    "found_in_source": False,
                    "kcal_per_100g": 0,
                    "protein_g_per_100g": 0,
                    "carbs_g_per_100g": 0,
                    "fat_g_per_100g": 0,
                    "fiber_g_per_100g": 0,
                }
            ]
        },
        est_payload={
            "foods": [
                {
                    "name": "Ev Yapımı Smoothie",
                    "kcal_per_100g": 90,
                    "protein_g_per_100g": 3,
                    "carbs_g_per_100g": 18,
                    "fat_g_per_100g": 1,
                    "fiber_g_per_100g": 2,
                }
            ]
        },
    )

    out = resolve_items([MealItemQuery("Ev Yapımı Smoothie", 200)], firecrawl=fc, coach=coach)
    assert out[0].source == "estimate"
    assert out[0].kcal == pytest.approx(180.0)
    assert coach.schemas == ["web_food_nutrition", "food_estimates"]


def test_search_web_nutrition_tool_handler():
    settings = Settings(_env_file=None)
    _, unconfigured = build_ask_tools(None, "u1", settings, integrations=None)
    assert "FIRECRAWL_API_KEY" in unconfigured["search_web_nutrition"]({"query": "Pınar protein süt"})

    fc = _FakeFirecrawl(
        [FirecrawlResult(title="Pınar", url="https://example.com/p", description="desc", excerpt="100ml: 68 kcal")]
    )
    integrations = Integrations(cipher=None, google=None, fatsecret=None, public_api_url="http://localhost", firecrawl=fc)
    _, configured = build_ask_tools(None, "u1", settings, integrations=integrations)
    raw = configured["search_web_nutrition"]({"query": "Pınar protein süt", "limit": 2})
    parsed = json.loads(raw)
    assert parsed == [
        {"title": "Pınar", "url": "https://example.com/p", "description": "desc", "excerpt": "100ml: 68 kcal"}
    ]
