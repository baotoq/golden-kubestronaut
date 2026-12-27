"""Check every question file. Run: python3 questions/check.py"""
import json
import sys
from pathlib import Path

root = Path(__file__).parent
errors, seen, total = [], set(), 0
for cert in json.loads((root / "index.json").read_text(encoding="utf-8")):
    if "file" not in cert:
        continue
    domains = {d["id"] for d in cert["domains"]}
    data = json.loads((root / cert["file"]).read_text(encoding="utf-8"))
    if data["cert"] != cert["cert"]:
        errors.append(f"{cert['file']}: cert does not match index.json")
    for q in data["questions"]:
        total += 1
        name = q.get("id", "?")
        checks = {
            "duplicate id": name not in seen,
            "id must start with the cert": name.startswith(cert["cert"].lower() + "-"),
            "unknown domain": q.get("domain") in domains,
            "level must be medium or hard": q.get("level") in ("medium", "hard"),
            "needs 4 different options": len(q.get("options", [])) == 4 and len(set(q["options"])) == 4,
            "answer must be 0-3": type(q.get("answer")) is int and 0 <= q["answer"] <= 3,
            "missing text": all(q.get(k) for k in ("question", "explanation")),
            "source must be https": str(q.get("source", "")).startswith("https://"),
        }
        errors += [f"{name}: {msg}" for msg, ok in checks.items() if not ok]
        seen.add(name)
print("\n".join(errors) if errors else f"OK: {total} questions")
sys.exit(bool(errors))
