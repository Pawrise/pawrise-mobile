#!/usr/bin/env python3
"""Répartit les tests d'interface iOS (XCUITest) en lots de durée comparable pour la CI.

Les tests sont découverts dans le code (classe + méthode `test…`), donc un nouveau test est
automatiquement réparti : rien à maintenir à la main. Les durées ci-dessous (secondes, mesurées
sur les runners macos-26 de GitHub) servent seulement à équilibrer les lots ; un test inconnu
compte pour DEFAULT_SECONDS.

Sortie (stdout) : JSON pour `strategy.matrix`, une entrée par lot :
  {"shard": 1, "label": "…", "only": "-only-testing:… …", "count": 3, "unit": true}
Le lot 1 lance aussi les tests unitaires (PawriseTests, quelques secondes).
"""
import json
import pathlib
import re
import sys

UI_TARGET = "PawriseUITests"
UNIT_TARGET = "PawriseTests"
DEFAULT_SECONDS = 120

# Durées observées (s) sur macos-26, moyenne de deux exécutions du 2026-12-14 (main 49260223091,
# PR 49264636462) ; elles varient beaucoup d'un runner à l'autre (jusqu'à ×3). À ajuster au besoin.
KNOWN_SECONDS = {
    "AlertScreenCaptureUITests/testCaptureAlertHealthScreens": 185,
    "OnboardingJourneyUITests/testPrivacyToggleThenDeleteAccount": 145,
    "OnboardingJourneyUITests/testSignupThroughCollarToHealthDashboard": 200,
    "OnboardingJourneyUITests/testDemoAccountChatsWithAssistant": 80,
    "OnboardingJourneyUITests/testSignupFormValidationPhoneAndPasswordVisibility": 120,
    "OnboardingJourneyUITests/testLoginButtonDisabledUntilValidAndPasswordVisibility": 95,
    "ScreenCaptureUITests/testCaptureChatScreens": 120,
    "ScreenCaptureUITests/testCaptureHealthScreens": 125,
    "ScreenCaptureUITests/testCaptureLoginScreen": 35,
    "ScreenCaptureUITests/testCaptureOnboardingScreens": 125,
    "ScreenCaptureUITests/testCaptureSettingsScreen": 55,
    "ScreenCaptureUITests/testCaptureSignupScreen": 40,
}

CLASS_RE = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|internal|open|final)\s+)*class\s+(\w+)\s*:")
OTHER_SCOPE_RE = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:public|internal|private|fileprivate)\s+)*(?:extension|struct|enum|protocol|actor)\s+\w+")
TEST_RE = re.compile(r"^\s*(?:@\w+\s+)*func\s+(test\w*)\s*\(")


def discover(ui_dir: pathlib.Path) -> list[str]:
    tests = []
    for path in sorted(ui_dir.rglob("*.swift")):
        current = None
        for line in path.read_text(encoding="utf-8").splitlines():
            if m := CLASS_RE.match(line):
                current = m.group(1)
            elif OTHER_SCOPE_RE.match(line):
                current = None
            elif (m := TEST_RE.match(line)) and current:
                tests.append(f"{current}/{m.group(1)}")
    return tests


def main() -> None:
    ui_dir = pathlib.Path(sys.argv[1])
    shard_count = int(sys.argv[2])
    tests = discover(ui_dir)
    if not tests:
        sys.exit(f"Aucun test d'interface trouvé dans {ui_dir}")
    if len(set(tests)) != len(tests):
        sys.exit(f"Tests en double : {tests}")
    shard_count = max(1, min(shard_count, len(tests)))

    # Plus longs d'abord, chacun dans le lot le moins chargé (LPT).
    shards = [{"seconds": 0, "tests": []} for _ in range(shard_count)]
    for test in sorted(tests, key=lambda t: -KNOWN_SECONDS.get(t, DEFAULT_SECONDS)):
        target = min(shards, key=lambda s: s["seconds"])
        target["tests"].append(test)
        target["seconds"] += KNOWN_SECONDS.get(test, DEFAULT_SECONDS)
    shards.sort(key=lambda s: s["seconds"])  # lot 1 = le plus léger, il prend aussi les tests unitaires

    matrix = []
    for index, shard in enumerate(shards, start=1):
        only = [f"-only-testing:{UI_TARGET}/{t}" for t in shard["tests"]]
        if index == 1:
            only.insert(0, f"-only-testing:{UNIT_TARGET}")
        classes = sorted({t.split("/")[0].removesuffix("UITests") for t in shard["tests"]})
        matrix.append({
            "shard": index,
            "label": f"{index}/{shard_count} · " + ", ".join(classes),
            "only": " ".join(only),
            "count": len(shard["tests"]),
            "unit": index == 1,
        })
        print(f"Lot {index} (~{shard['seconds']} s) : {', '.join(shard['tests'])}", file=sys.stderr)
    print(json.dumps(matrix, separators=(",", ":")))


if __name__ == "__main__":
    main()
