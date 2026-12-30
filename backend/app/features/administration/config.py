"""Optional, server-only PP integrations. Never read secrets from a web request."""

import json
import os
from pathlib import Path


def configure_pp(config: Path):
    integration = config / "integrations-pp.json"
    if not integration.exists():
        return
    if integration.is_symlink() or integration.stat().st_mode & 0o077:
        raise PermissionError("Configuration PP non privée")
    flags = json.loads(integration.read_text())
    if not isinstance(flags, dict) or not set(flags) <= {"push", "ticketing"}:
        raise ValueError("Options PP inconnues")
    if flags.get("push") is True:
        key = config / "firebase-push-pp.json"
        if not key.is_file() or key.is_symlink() or key.stat().st_mode & 0o077:
            raise PermissionError("Identité Firebase PP indisponible")
        os.environ["GOOGLE_APPLICATION_CREDENTIALS"] = str(key)
        os.environ["MPEPO_FCM_PP"] = "1"
    if flags.get("ticketing") is True:
        cards = config / "approved-test-cards.json"
        if not cards.is_file() or cards.is_symlink() or cards.stat().st_mode & 0o077:
            raise PermissionError("Configuration PP indisponible")
        config_cards = json.loads(cards.read_text())
        if not config_cards or not set(config_cards) <= {"visa", "mastercard"}:
            raise ValueError("Marque PP invalide")
        for brand, details in config_cards.items():
            if set(details) != {"holder", "expiry", "number"}:
                raise ValueError("Champs de carte PP invalides")
            for field, value in details.items():
                os.environ[f"TRAVELPORT_TEST_{brand.upper()}_{field.upper()}"] = value
        os.environ["TRAVELPORT_TEST_TICKETING"] = "1"
