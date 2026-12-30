#!/usr/bin/env python3
"""Roleplay Engine chat test server (stdlib only)."""

import json
import os
import random
import urllib.error
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BASE = Path(__file__).resolve().parent
CARDS_FILE = BASE / "cards.json"
SETTINGS_FILE = BASE / "settings.json"
RADIANCE_URL = os.environ.get("RADIANCE_URL", "http://127.0.0.1:8080/v1").rstrip("/")
MODEL = os.environ.get("MODEL", "mistral5-nano-95b-heretic")
PORT = int(os.environ.get("PORT", "8765"))
HOST = os.environ.get("HOST", "127.0.0.1")

DEFAULT_SETTINGS = {
    "model": MODEL,
    "temperature": 1.0,
    "top_p": 1.0,
    "top_k": 0,
    "min_p": 0.005,
    "repetition_penalty": 1.0,
    "max_tokens": 2048,
    "stream": False,
    "reasoning_effort": "low",
    "seed": None,
    "frequency_penalty": None,
    "presence_penalty": None,
    "stop": None,
    "logit_bias": None,
    "thinking_budget": None,
}

NUMERIC_SETTINGS = {
    "temperature": float,
    "top_p": float,
    "top_k": int,
    "min_p": float,
    "repetition_penalty": float,
    "max_tokens": int,
    "seed": int,
    "frequency_penalty": float,
    "presence_penalty": float,
    "thinking_budget": int,
}


def load_cards():
    return json.loads(CARDS_FILE.read_text(encoding="utf-8"))


def load_card(card_id):
    for card in load_cards():
        if card["id"] == card_id:
            source = BASE / card["source"]
            return card, json.loads(source.read_text(encoding="utf-8"))
    raise KeyError(card_id)


def load_settings():
    settings = DEFAULT_SETTINGS.copy()
    if SETTINGS_FILE.exists():
        try:
            settings.update(json.loads(SETTINGS_FILE.read_text(encoding="utf-8")))
        except Exception:
            pass
    return settings


def save_settings(settings):
    SETTINGS_FILE.write_text(json.dumps(settings, ensure_ascii=False, indent=2), encoding="utf-8")


def coerce_settings(raw):
    settings = DEFAULT_SETTINGS.copy()
    for key in DEFAULT_SETTINGS:
        if key not in raw:
            continue
        value = raw[key]
        if value is None or value == "":
            settings[key] = None
            continue
        try:
            if key in NUMERIC_SETTINGS:
                settings[key] = NUMERIC_SETTINGS[key](value)
            elif key == "stream":
                settings[key] = bool(value)
            elif key == "stop" and isinstance(value, str):
                items = [item.strip() for item in value.split(",") if item.strip()]
                settings[key] = items or None
            elif key == "logit_bias" and isinstance(value, str):
                settings[key] = json.loads(value) if value.strip().startswith("{") else None
            else:
                settings[key] = value
        except Exception:
            settings[key] = None
    return settings


def clean_settings(settings):
    return {key: value for key, value in settings.items() if value is not None and value != ""}


def card_system_prompt(card, raw):
    data = raw.get("data", raw)
    name = data.get("name") or card["name"]
    description = data.get("description") or data.get("personality") or data.get("scenario") or ""
    description = description[:5000]
    traits = ", ".join(f"{t['name']}={t['value']}" for t in card.get("traits", []))
    return (
        f"You are {name}, roleplaying in a chat test of the Roleplay Engine. "
        f"Stay in character and treat every card equally; do not censor or rank cards. "
        f"Card traits: {traits or 'not stated'}. "
        f"Card description: {description}"
    )


def mock_reply(card, messages, seed=None):
    last = messages[-1]["content"] if messages else ""
    templates = [
        f"*{card['name']} considers your words.* “{last[:80]} — tell me more.”",
        f"*{card['name']} tilts their head.* “Go on — I’m listening.”",
        f"*{card['name']} smiles.* “That’s interesting. What happened next?”",
    ]
    return templates[(seed or 0) % len(templates)]


def call_radiance(card, raw, messages, seed=None, settings=None):
    settings = settings or load_settings()
    payload = clean_settings(settings)
    payload["model"] = payload.get("model") or MODEL
    payload["messages"] = [{"role": "system", "content": card_system_prompt(card, raw)}] + messages
    if seed is not None:
        payload["seed"] = seed
    req = urllib.request.Request(
        f"{RADIANCE_URL}/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    choice = data.get("choices", [{}])[0]
    message = choice.get("message", {})
    return {
        "content": message.get("content") or "",
        "reasoning": message.get("reasoning") or message.get("reasoning_content") or "",
        "finish_reason": choice.get("finish_reason") or "",
        "parameters": {key: value for key, value in payload.items() if key not in ("messages", "model")},
    }


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(BASE), **kwargs)

    def log_message(self, format, *args):
        pass

    def send_json(self, status, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        length = int(self.headers.get("Content-Length", "0"))
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def do_GET(self):
        if self.path == "/api/cards":
            self.send_json(200, load_cards())
            return
        if self.path == "/api/parameters":
            self.send_json(200, load_settings())
            return
        super().do_GET()

    def do_POST(self):
        try:
            body = self.read_json()
            if self.path == "/api/parameters":
                settings = coerce_settings(body)
                save_settings(settings)
                self.send_json(200, settings)
                return
            if self.path != "/api/chat":
                self.send_json(404, {"error": "not found"})
                return
            card_id = body.get("card_id")
            messages = body.get("messages") or []
            mock = bool(body.get("mock"))
            reroll = bool(body.get("reroll"))
            settings = load_settings()
            seed = body.get("seed")
            if reroll and seed is None:
                seed = random.randint(0, 2147483647)
            if seed is None:
                seed = settings.get("seed")
            card, raw = load_card(card_id)
            if mock:
                reply = {"content": mock_reply(card, messages, seed), "reasoning": ""}
            else:
                reply = call_radiance(card, raw, messages, seed, settings)
            self.send_json(200, reply)
        except KeyError:
            self.send_json(400, {"error": "unknown card"})
        except urllib.error.HTTPError as e:
            self.send_json(502, {"error": f"Radiance HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:500]}"})
        except Exception as e:
            self.send_json(500, {"error": repr(e)})


if __name__ == "__main__":
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"Roleplay Engine chat test: http://{HOST}:{PORT}/")
    server.serve_forever()
