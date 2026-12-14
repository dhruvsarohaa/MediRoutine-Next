from dataclasses import dataclass, field
import os
from pathlib import Path

from dotenv import dotenv_values


@dataclass(frozen=True, slots=True)
class Settings:
    firebase_project: str | None = None
    gemini_api_keys: tuple[str, ...] = field(default=(), repr=False)
    anthropic_api_key: str | None = field(default=None, repr=False)
    claude_scan_model: str = "claude-sonnet-5-5"
    gemini_voice_model: str = "gemini-3.5-flash-lite"
    claude_voice_enabled: bool = False
    cors_origins: tuple[str, ...] = ()
    google_places_api_key: str | None = field(default=None, repr=False)
    doctor_evidence_file: str | None = None
    evitalrx_pharmacies_file: str | None = None

    @classmethod
    def from_env(cls, env_file: Path | None = None) -> "Settings":
        default_path = Path(__file__).with_name(".env")
        path = env_file or Path(os.environ.get("MEDIROUTINE_NEXT_ENV_FILE") or default_path)
        values = {**dotenv_values(path, interpolate=False), **os.environ}

        def value(name: str) -> str:
            return (values.get(name) or "").strip()

        defaults = cls()
        keys = (part.strip() for part in (*value("GEMINI_API_KEYS").split(","), value("GEMINI_API_KEY")))
        return cls(
            firebase_project=value("FIREBASE_AUTH_PROJECT") or None,
            gemini_api_keys=tuple(dict.fromkeys(key for key in keys if key)),
            anthropic_api_key=value("ANTHROPIC_API_KEY") or None,
            claude_scan_model=value("CLAUDE_SCAN_MODEL") or defaults.claude_scan_model,
            gemini_voice_model=value("GEMINI_VOICE_MODEL") or defaults.gemini_voice_model,
            claude_voice_enabled=value("CLAUDE_VOICE_ENABLED").lower() == "true",
            cors_origins=tuple(origin.strip() for origin in value("CORS_ORIGINS").split(",") if origin.strip()),
            google_places_api_key=value('GOOGLE_PLACES_API_KEY') or None,
            doctor_evidence_file=value('DOCTOR_EVIDENCE_FILE') or None,
            evitalrx_pharmacies_file=value('EVITALRX_PHARMACIES_FILE') or None,
        )
