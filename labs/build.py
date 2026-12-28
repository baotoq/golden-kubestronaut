"""Tạo labs/<cert>.json cho trang học từ các file lab. Chạy: python3 labs/build.py (thêm --check để chỉ kiểm tra)"""
import json
import subprocess
import sys
from pathlib import Path

root = Path(__file__).parent
KEYS = ["DOMAIN", "MINUTES", "TITLE", "DOC", "TASK", "HINT", "WHY", "HOST"]
SCRIPT = '. "$1/lib.sh"; HOST=; . "$2"; for k in ' + " ".join(KEYS) + '; do printf "%s\\0" "${!k}"; done; solution_of "$2"'


def read(path):
    out = subprocess.run(["bash", "-c", SCRIPT, "_", root, path], capture_output=True, text=True, check=True).stdout
    *values, solution = out.split("\0")
    lab = {k.lower(): v.strip() for k, v in zip(KEYS, values)}
    lab["minutes"] = int(lab["minutes"])
    if not lab["host"]:
        del lab["host"]
    return {"id": f"{path.parent.name}-lab-{path.name[:2]}", **lab, "solution": solution.strip("\n")}


def build(cert):
    labs = [read(p) for p in sorted((root / cert).glob("*.sh"))]
    return json.dumps({"cert": cert.upper(), "labs": labs}, ensure_ascii=False, indent=1) + "\n"


if __name__ == "__main__":
    stale = []
    for cert in ("ica", "ckne", "lfcs", "cnpe"):
        target, text = root / f"{cert}.json", build(cert)
        if "--check" in sys.argv:
            if not target.exists() or target.read_text(encoding="utf-8") != text:
                stale.append(target.name)
        else:
            target.write_text(text, encoding="utf-8")
            print(target.name, text.count('"id"'))
    if stale:
        sys.exit("Cũ, cần chạy python3 labs/build.py: " + ", ".join(stale))
