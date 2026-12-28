"""Check every question and lesson file. Run: python3 questions/check.py"""
import json
import sys
from pathlib import Path

root = Path(__file__).parent
BLOCKS = {"p", "h", "terms", "code", "flow", "note"}
errors, seen, total, lessons, exams = [], set(), 0, 0, 0
for cert in json.loads((root / "index.json").read_text(encoding="utf-8")):
    if "file" not in cert:
        continue
    domains = {d["id"] for d in cert["domains"]}
    data = json.loads((root / cert["file"]).read_text(encoding="utf-8"))
    if data["cert"] != cert["cert"]:
        errors.append(f"{cert['file']}: cert does not match index.json")
    extra = []
    if "exam" in cert:
        extra = json.loads((root.parent / cert["exam"]["file"]).read_text(encoding="utf-8"))["questions"]
        exams += len(extra)
        texts = [q["question"] for q in data["questions"] + extra]
        if len(set(texts)) != len(texts):
            errors.append(f"{cert['cert']}: the same question appears twice")
    total += len(data["questions"])
    for q in data["questions"] + extra:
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
    if "lessons" in cert:
        ids = {q["id"] for q in data["questions"]}
        for lesson in json.loads((root.parent / cert["lessons"]).read_text(encoding="utf-8"))["lessons"]:
            name = lesson["id"]
            checks = {
                "duplicate id": name not in seen,
                "unknown domain": lesson["domain"] in domains,
                "unknown question id": lesson["questions"] and set(lesson["questions"]) <= ids,
                "unknown block": all(len(b) == 1 and set(b) <= BLOCKS for b in lesson["blocks"]),
                "source must be https": all(u.startswith("https://") for u in lesson["sources"]),
            }
            errors += [f"{name}: {msg}" for msg, ok in checks.items() if not ok]
            seen.add(name)
            lessons += 1
print("\n".join(errors) if errors else f"OK: {total} questions, {lessons} lessons, {exams} exam questions")
sys.exit(bool(errors))
