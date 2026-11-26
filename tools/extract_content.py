#!/usr/bin/env python3
"""Extract the 聪聪学堂 (congcong-school) primary-school curriculum into a
compact JSON pack for the offline R36S handheld app.

Source: https://github.com/wuwangzhang1216/congcong-school (MIT license).
Cached locally at <workspace>/.build/congcong-src/repo (output/ folder holds
the structured curriculum: outlines + per-unit quizzes).

Usage:
  python tools/extract_content.py            # build from the cached repo
  python tools/extract_content.py --fetch    # download + unpack the tarball

Output schema (data/content.json):
  meta        provenance
  tracks      语文/数学/英语/科学
  textbooks   one per outline file, grouped by (track, grade)
  units       reading blocks (knowledge points + summaries) + quiz items
Quiz item types: mcq (choice / true_false) and reveal (fill_blank etc.),
every item keeps the upstream explanation for feedback display.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # school-buddy/
WORKSPACE = ROOT.parent                                  # r36s-demo-main/
DEFAULT_REPO = WORKSPACE / ".build" / "congcong-src" / "repo"
OUTPUT = ROOT / "data" / "content.json"
UPSTREAM_URL = "https://github.com/wuwangzhang1216/congcong-school"
TARBALL = WORKSPACE / ".build" / "congcong-src" / "congcong.tar"

TRACKS = [
    {"id": "chinese", "name": "语文", "brief": "课文知识 · 字词句"},
    {"id": "math", "name": "数学", "brief": "数与运算 · 图形 · 应用"},
    {"id": "english", "name": "英语", "brief": "PEP 词汇 · 句型"},
    {"id": "science", "name": "科学", "brief": "物质 · 生命 · 地球"},
]

GRADE_CHARS = {"一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6}


SYMBOL_MAP = {
    "​": "", "‌": "", "﻿": "",
    "।": "。",
    "↔": "←→", "⇄": "←→",          # <-> arrows
    "−": "-",                             # minus sign
    "✓": "√",
    "⁹": "^9", "⁻": "^-", "ⁿ": "^n",
    "₁": "_1", "₂": "_2",
    "¹": "^1", "²": "²", "³": "³",
}


def clean_text(s) -> str:
    """Map DengXian-missing symbols to safe equivalents; drop emoji-plane."""
    if not isinstance(s, str):
        return s
    for k, v in SYMBOL_MAP.items():
        s = s.replace(k, v)
    return "".join(ch for ch in s if ord(ch) <= 0xFFFF)


class Extractor:
    def __init__(self, repo: Path):
        self.repo = repo
        self.warnings: list[str] = []
        self.question_count = 0

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)

    # ------------------------------------------------------------- parsing --
    def parse_textbook_name(self, stem: str, track: str) -> dict | None:
        """'义务教育教科书·语文一年级上册（2026秋版）' -> grade/semester/edition."""
        t = stem.replace(" ", "")
        m = re.search(r"[一二三四五六]年级", t)
        if not m:
            self.warn(f"no grade in '{stem}'")
            return None
        grade = GRADE_CHARS[m.group(0)[0]]
        semester = "上" if "上册" in t else ("下" if "下册" in t else "全")
        variant = ""
        vm = re.search(r"（([^（）]+)）\s*$", t)
        if vm:
            variant = vm.group(1)
        return {"grade": grade, "semester": semester, "variant": variant}

    @staticmethod
    def quiz_files_for(outline_path: Path) -> list[Path]:
        """outlines/<stem>.json -> quizzes/<stem>_unit<N>.json, one file per unit."""
        qdir = outline_path.parent.parent / "quizzes"
        norm = re.sub(r"\s+", "", outline_path.stem)
        out: list[Path] = []
        if not qdir.exists():
            return out
        for f in sorted(qdir.glob("*_unit*.json")):
            m = re.match(r"^(.*)_unit(\d+)$", re.sub(r"\s+", "", f.stem))
            if m and m.group(1) == norm:
                out.append(f)
        return out

    def harvest_questions(self, node, source: str, unit_key: str, out: list) -> None:
        if isinstance(node, dict):
            if "question" in node and "answer" in node and node.get("type"):
                self.question_count += 1
                q = clean_text(str(node.get("question", "")).strip())
                answer = clean_text(str(node.get("answer", "")).strip())
                options = [clean_text(str(o).strip()) for o in node.get("options", []) if str(o).strip()]
                qtype = str(node.get("type", ""))
                qid = f"q_{unit_key}_{source}_{self.question_count}"
                item: dict = {
                    "id": qid, "type": qtype, "question": q, "answer": answer,
                    "explanation": clean_text(str(node.get("explanation", ""))).strip(),
                    "difficulty": node.get("difficulty", 1), "source": source,
                }
                if qtype == "choice" and len(options) >= 2:
                    if answer not in options:
                        options.append(answer)   # keep it answerable
                    item["type"] = "mcq"
                    item["options"] = options
                elif qtype == "true_false":
                    norm = answer.lower().strip()
                    if norm in ("对", "正确", "true", "t", "√", "是"):
                        item["answer"] = "对"
                    elif norm in ("错", "错误", "false", "f", "×", "x", "否"):
                        item["answer"] = "错"
                    else:
                        item["type"] = "reveal"   # unrecognizable wording
                    if item["type"] == "mcq":
                        item["options"] = ["对", "错"]
                else:
                    item["type"] = "reveal"
                if item["question"] and item["answer"]:
                    out.append(item)
                else:
                    self.question_count -= 1
                return
            for v in node.values():
                self.harvest_questions(v, source, unit_key, out)
        elif isinstance(node, list):
            for v in node:
                self.harvest_questions(v, source, unit_key, out)

    # ------------------------------------------------------------ reading ---
    def unit_blocks(self, outline_unit: dict, summary: list) -> list[dict]:
        blocks: list[dict] = []
        for kp in outline_unit.get("knowledge_points", []):
            name = clean_text(str(kp.get("name", "")).strip())
            desc = clean_text(str(kp.get("description", "")).strip())
            if name:
                blocks.append({"type": "h3", "runs": [{"s": "t", "t": name}]})
            if desc:
                blocks.append({"type": "para", "runs": [{"s": "t", "t": desc}]})
        if summary:
            blocks.append({"type": "h2", "runs": [{"s": "t", "t": "知识总结"}]})
            for item in summary:
                core = clean_text(str(item.get("core_concept", "")).strip())
                if core:
                    blocks.append({"type": "tip", "title": "核心概念", "runs": [{"s": "t", "t": core}]})
                formula = clean_text(str(item.get("key_formula", "")).strip())
                if formula:
                    blocks.append({"type": "tip", "title": "口诀 / 公式", "runs": [{"s": "b", "t": formula}]})
                mistakes = item.get("common_mistakes", [])
                if mistakes:
                    blocks.append({"type": "h3", "runs": [{"s": "t", "t": "易错提醒"}]})
                    for m in mistakes:
                        blocks.append({"type": "para", "runs": [{"s": "t", "t": "· " + clean_text(str(m).strip())}]})
        return blocks


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", type=Path, default=DEFAULT_REPO)
    ap.add_argument("--out", type=Path, default=OUTPUT)
    ap.add_argument("--fetch", action="store_true", help="download the upstream tarball")
    args = ap.parse_args()

    repo: Path = args.repo
    if args.fetch or not repo.exists():
        repo.parent.mkdir(parents=True, exist_ok=True)
        tar = TARBALL
        if not tar.exists():
            subprocess.run(
                ["gh", "api", f"repos/wuwangzhang1216/congcong-school/tarball/main",
                 ], check=True, stdout=open(tar, "wb"))
        import tarfile
        with tarfile.open(tar) as tf:
            members = tf.getmembers()
            top = members[0].name.split("/")[0]
            tf.extractall(repo.parent)
            extracted = repo.parent / top
            if extracted != repo:
                if repo.exists():
                    subprocess.run(["rm", "-rf", str(repo)], check=True)
                extracted.rename(repo)

    ex = Extractor(repo)
    textbooks: list[dict] = []
    units_out: list[dict] = []

    for track in TRACKS:
        tid = track["id"]
        out_dir = repo / "output" / tid
        if not out_dir.exists():
            ex.warn(f"missing subject dir: {out_dir}")
            continue
        # stable ordering: 一上, 一下, 二上 ... variants follow their base book
        def edition_key(path: Path) -> tuple:
            info = ex.parse_textbook_name(path.stem, tid) or {"grade": 0, "semester": "", "variant": ""}
            return (info["grade"], 0 if info["semester"] == "上" else 1, info["variant"])
        outline_files = sorted(out_dir.glob("outlines/*.json"), key=edition_key)
        for oi, outline_path in enumerate(outline_files):
            info = ex.parse_textbook_name(outline_path.stem, tid)
            if info is None:
                continue
            try:
                book = json.loads(outline_path.read_text(encoding="utf-8"))
            except Exception as e:
                ex.warn(f"outline parse fail {outline_path.name}: {e}")
                continue
            quiz_units: dict[int, dict] = {}
            for qpath in ex.quiz_files_for(outline_path):
                try:
                    qd = json.loads(qpath.read_text(encoding="utf-8"))
                    # a quiz file is a single unit object (unit_test/exam/summary)
                    if isinstance(qd, dict) and qd.get("unit_number") is not None:
                        quiz_units[int(qd["unit_number"])] = qd
                except Exception as e:
                    ex.warn(f"quiz parse fail {qpath.name}: {e}")
            edition_tag = f"（{info['variant']}）" if info["variant"] else ""
            tb_id = f"{tid}_g{info['grade']}{info['semester']}_{oi}"
            title = re.sub(r"^义务教育教科书[·\.]?", "", book.get("textbook") or outline_path.stem)
            title = re.sub(r"（[^（）]+）$", "", title).strip() or outline_path.stem
            unit_ids = []
            for u in book.get("units", []):
                num = u.get("unit_number")
                utitle = clean_text(str(u.get("title", "")).strip())
                if num is None or not utitle:
                    continue
                unit_id = f"{tb_id}_u{int(num):02d}"
                summary = []
                qu = quiz_units.get(int(num))
                quiz_items: list[dict] = []
                if qu:
                    base = qu.get("unit_test", {}).get("questions", [])
                    exam = qu.get("exam", {}).get("questions", [])
                    pre = ex.question_count
                    ex.harvest_questions(base, "test", unit_id, quiz_items)
                    n_test = ex.question_count - pre
                    pre = ex.question_count
                    ex.harvest_questions({"qs": exam}, "exam", unit_id, quiz_items)
                    summary = qu.get("knowledge_summary", []) or []
                unit_ids.append(unit_id)
                units_out.append({
                    "id": unit_id,
                    "textbook": tb_id,
                    "track": tid,
                    "number": int(num),
                    "title": utitle,
                    "blocks": ex.unit_blocks(u, summary),
                    "quiz": quiz_items,
                })
            textbooks.append({
                "id": tb_id,
                "track": tid,
                "grade": info["grade"],
                "semester": info["semester"],
                "edition": edition_tag,
                "title": title,
                "units": unit_ids,
            })

    content = {
        "meta": {
            "title": "School Buddy",
            "source": "congcong-school",
            "sourceTitle": "聪聪学堂",
            "sourceUrl": UPSTREAM_URL,
            "license": "MIT",
            "author": "wuwangzhang1216",
            "generatedBy": "school-buddy/tools/extract_content.py",
        },
        "tracks": TRACKS,
        "textbooks": textbooks,
    }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(content, ensure_ascii=False, indent=1), encoding="utf-8")

    # units are split per track so the 1GB handheld only loads one subject
    for track in TRACKS:
        tid = track["id"]
        track_units = [u for u in units_out if u["track"] == tid]
        path = args.out.parent / f"units_{tid}.json"
        path.write_text(json.dumps({"units": track_units}, ensure_ascii=False), encoding="utf-8")

    n_quiz = sum(len(u["quiz"]) for u in units_out)
    print(f"tracks={len(TRACKS)} textbooks={len(textbooks)} units={len(units_out)} "
          f"questions={n_quiz} harvested={ex.question_count}")
    by_track: dict[str, int] = {}
    for t in textbooks:
        by_track[t["track"]] = by_track.get(t["track"], 0) + 1
    print("textbooks by track:", by_track)
    for track in TRACKS:
        p = args.out.parent / f"units_{track['id']}.json"
        print(f"  units_{track['id']}.json: {p.stat().st_size / 1024 / 1024:.1f} MB")
    if ex.warnings:
        print(f"warnings: {len(ex.warnings)}")
        for w in ex.warnings[:30]:
            print("  W:", w)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
