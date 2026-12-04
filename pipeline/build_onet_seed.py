"""Builds the O*NET task seed for Supabase from Eloundou et al. (2023), "GPTs are GPTs".

Source: github.com/openai/GPTs-are-GPTs (MIT), pinned below. It carries 19,265
O*NET task statements for 923 occupations with exposure labels:
  beta            0 / 0.5 / 1   theoretical LLM exposure (1 = LLM alone halves the time)
  gpt4_automation T0..T4        degree of automation the task allows

Anthropic Economic Index usage shares are layered on later (scripts run in CI,
the Hugging Face host is not reachable from every build machine).

Usage:  python pipeline/build_onet_seed.py [path/to/full_labelset.tsv]
Writes: backend/supabase/seed/occupations.csv, backend/supabase/seed/onet_tasks.csv
"""

from __future__ import annotations

import csv
import io
import pathlib
import sys
import urllib.request

PINNED_SHA = "0471612fef3cc22b74fb884d27bff9dbd3770582"
SOURCE_URL = f"https://raw.githubusercontent.com/openai/GPTs-are-GPTs/{PINNED_SHA}/data/full_labelset.tsv"
ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "backend/supabase/seed"
TIERS = {"T0", "T1", "T2", "T3", "T4"}


def load(path: str | None) -> list[dict]:
    if path:
        text = pathlib.Path(path).read_text(encoding="utf-8")
    else:
        with urllib.request.urlopen(SOURCE_URL, timeout=60) as resp:  # noqa: S310 (pinned https URL)
            text = resp.read().decode("utf-8")
    return list(csv.DictReader(io.StringIO(text), delimiter="\t"))


def build(rows: list[dict]) -> tuple[list[dict], list[dict]]:
    occupations: dict[str, str] = {}
    tasks: list[dict] = []
    seen: set[int] = set()
    for r in rows:
        soc = r["O*NET-SOC Code"].strip()
        title = r["Title"].strip()
        try:
            task_id = int(float(r["Task ID"]))
        except ValueError:
            continue
        if task_id in seen:
            continue
        seen.add(task_id)
        beta = float(r["beta"]) if r["beta"] not in ("", None) else None
        tier = r["gpt4_automation"].strip() if r["gpt4_automation"].strip() in TIERS else None
        occupations.setdefault(soc, title)
        tasks.append({
            "task_id": task_id,
            "soc_code": soc,
            "task": " ".join(r["Task"].split()),
            "task_type": r["Task Type"].strip() or None,
            "beta": beta,
            "automation_tier": tier,
        })
    occ_rows = [{"soc_code": k, "title": v} for k, v in sorted(occupations.items())]
    tasks.sort(key=lambda t: (t["soc_code"], t["task_id"]))
    return occ_rows, tasks


def write_csv(path: pathlib.Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()), lineterminator="\n")
        w.writeheader()
        for row in rows:
            w.writerow({k: ("" if v is None else v) for k, v in row.items()})


def main() -> None:
    rows = load(sys.argv[1] if len(sys.argv) > 1 else None)
    occ, tasks = build(rows)
    write_csv(OUT / "occupations.csv", occ)
    write_csv(OUT / "onet_tasks.csv", tasks)
    print(f"{len(occ)} occupations, {len(tasks)} tasks -> {OUT}")


if __name__ == "__main__":
    main()
