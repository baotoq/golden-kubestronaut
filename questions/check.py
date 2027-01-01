"""Check every question, lesson and lab file. Run: python3 questions/check.py"""
import json
import subprocess
import sys
from pathlib import Path

root = Path(__file__).parent
BLOCKS = {"p", "h", "terms", "code", "flow", "note"}
errors, seen, total, lessons, exams, labs = [], set(), 0, 0, 0, 0
for cert in json.loads((root / "index.json").read_text(encoding="utf-8")):
    if "file" not in cert and "labs" not in cert:
        continue
    domains = {d["id"] for d in cert["domains"]}
    data = {"cert": cert["cert"], "questions": []}
    if "file" in cert:
        data = json.loads((root / cert["file"]).read_text(encoding="utf-8"))
    lab_ids = []
    if "labs" in cert:
        for lab in json.loads((root.parent / cert["labs"]).read_text(encoding="utf-8"))["labs"]:
            name = lab["id"]
            checks = {
                "duplicate id": name not in seen,
                "id must start with the cert": name.startswith(cert["cert"].lower() + "-lab-"),
                "unknown domain": lab["domain"] in domains,
                "missing text": all(lab.get(k) for k in ("title", "minutes", "task", "hint", "solution", "why")),
                "doc must be https": lab["doc"].startswith("https://"),
            }
            errors += [f"{name}: {msg}" for msg, ok in checks.items() if not ok]
            seen.add(name)
            lab_ids.append(name)
        labs += len(lab_ids)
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
            "code must be text": isinstance(q.get("code", "x"), str) and q.get("code", "x"),
            "source must be https": str(q.get("source", "")).startswith("https://"),
        }
        errors += [f"{name}: {msg}" for msg, ok in checks.items() if not ok]
        seen.add(name)
    if "lessons" in cert:
        ids, taught = {q["id"] for q in data["questions"]}, set()
        for lesson in json.loads((root.parent / cert["lessons"]).read_text(encoding="utf-8"))["lessons"]:
            name = lesson["id"]
            checks = {
                "duplicate id": name not in seen,
                "unknown domain": lesson["domain"] in domains,
                "needs questions or labs": lesson.get("questions") or lesson.get("labs"),
                "unknown question id": set(lesson.get("questions", [])) <= ids,
                "unknown lab id": set(lesson.get("labs", [])) <= set(lab_ids),
                "unknown block": all(len(b) == 1 and set(b) <= BLOCKS for b in lesson["blocks"]),
                "source must be https": all(u.startswith("https://") for u in lesson["sources"]),
            }
            errors += [f"{name}: {msg}" for msg, ok in checks.items() if not ok]
            seen.add(name)
            taught |= set(lesson.get("labs", []))
            lessons += 1
        errors += [f"{name}: no lesson leads to this lab" for name in lab_ids if name not in taught]
build = subprocess.run([sys.executable, root.parent / "labs" / "build.py", "--check"], capture_output=True, text=True)
if build.returncode:
    errors.append(build.stderr.strip())
print("\n".join(errors) if errors else f"OK: {total} questions, {lessons} lessons, {exams} exam questions, {labs} labs")
sys.exit(bool(errors))
