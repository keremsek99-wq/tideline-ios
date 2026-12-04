"""Writes model/test_vectors.json and model/sample_profile.json from tideline_model.

Run after any change to the model; CI fails if the committed files drift
(pipeline/tests/test_model.py regenerates and compares).
"""

from __future__ import annotations

import json
import pathlib

import tideline_model as m

ROOT = pathlib.Path(__file__).resolve().parents[1]

DEFAULT_TIDE = m.TideConfig(h50_hours=27.0, measured_at="2026-11-20")

SAMPLE_ROLE = "Product Marketing Manager"
# name, hours/week, factors, move kind, move text
SAMPLE_TASKS = [
    ("Competitor intel", 4, m.TaskFactors(90, ambiguity=0.2, beta=1.0), "delegate",
     "A research agent runs the weekly teardown overnight. You spend 20 minutes on what it means."),
    ("Metrics report", 5, m.TaskFactors(120, beta=1.0, automation_tier="T3"), "delegate",
     "Automate the pull and the narrative draft. Keep the one decision it should trigger."),
    ("Launch copy", 6, m.TaskFactors(60, ambiguity=0.3, beta=1.0), "augment",
     "An agent drafts ten variants against your brief. You pick, cut and own the voice."),
    ("Sales decks", 3, m.TaskFactors(240, accountability=0.2, ambiguity=0.4, beta=0.5), "prepare",
     "Template it now so an agent can own it soon. Free the hours before the water does."),
    ("Positioning", 6, m.TaskFactors(900, accountability=0.6, ambiguity=0.9, beta=0.5), "climb",
     "Own the narrative calls. Let AI bring the research; you bring the bet and the reasons."),
    ("Pricing calls", 4, m.TaskFactors(240, trust=0.3, accountability=1.0, ambiguity=0.7, beta=0.5), "climb",
     "Accountability is altitude. Put your name on the recommendation, not just the analysis."),
    ("Customer interviews", 5, m.TaskFactors(60, trust=1.0, accountability=0.2, ambiguity=0.8, beta=0.5), "climb",
     "Trust and presence stay scarce. Two more interviews a month moves hours uphill."),
    ("Exec alignment", 7, m.TaskFactors(120, physical=0.2, trust=1.0, accountability=0.8, ambiguity=1.0, beta=0.0), "hold",
     "Judgment under ambiguity between people. Protect this time; it is your summit."),
]


def tide_json(cfg: m.TideConfig) -> dict:
    return {
        "h50Hours": cfg.h50_hours,
        "measuredAt": cfg.measured_at,
        "reliability": cfg.reliability,
        "source": cfg.source,
        "scenarios": [{"id": s.id, "label": s.label, "doublingMonths": s.doubling_months} for s in cfg.scenarios],
    }


def factors_json(f: m.TaskFactors) -> dict:
    return {
        "unitMinutes": f.unit_minutes,
        "physical": f.physical,
        "trust": f.trust,
        "accountability": f.accountability,
        "ambiguity": f.ambiguity,
        "beta": f.beta,
        "automationTier": f.automation_tier,
    }


def build() -> tuple[dict, dict]:
    cfg = DEFAULT_TIDE
    tasks = []
    pairs = []
    for i, (name, hours, f, kind, text) in enumerate(SAMPLE_TASKS):
        e = m.elevation(f)
        pairs.append((e, float(hours)))
        tasks.append({
            "id": f"sample-{i + 1}",
            "name": name,
            "hoursPerWeek": hours,
            "elevation": e,
            "factors": factors_json(f),
            "move": {"kind": kind, "text": text},
        })
    profile = {"role": SAMPLE_ROLE, "socCode": "11-2021.00", "tasks": tasks}

    elevation_cases = [
        {"factors": factors_json(f), "elevation": m.elevation(f)}
        for f in [
            m.TaskFactors(1),
            m.TaskFactors(60),
            m.TaskFactors(480, beta=1.0, automation_tier="T4"),
            m.TaskFactors(30, physical=1.0, trust=1.0, accountability=1.0, ambiguity=1.0, beta=0.0, automation_tier="T0"),
            m.TaskFactors(10_000_000),
        ]
    ] + [{"factors": t["factors"], "elevation": t["elevation"]} for t in tasks]

    level = m.water_level(cfg)
    vectors = {
        "pointsPerDoubling": round(m.POINTS_PER_DOUBLING, 6),
        "tide": tide_json(cfg),
        "waterLevel": level,
        "elevations": elevation_cases,
        "levelAt": [
            {"months": mo, "scenario": s, "level": round(m.level_at(cfg, mo, s), 2)}
            for s in ("drift", "trend", "foom") for mo in (0, 6, 12, 24, 48)
        ],
        "sampleProfile": {
            "underwaterShareNow": round(m.underwater_share(pairs, level), 4),
            "horizonMonths": {s: round(m.horizon_months(cfg, pairs, s), 2) for s in ("drift", "trend", "foom")},
            "statuses": [
                m.status(cfg, e, is_summit=(e == max(x for x, _ in pairs))) for e, _ in pairs
            ],
        },
    }
    return vectors, profile


def main() -> None:
    vectors, profile = build()
    (ROOT / "model").mkdir(exist_ok=True)
    (ROOT / "model/test_vectors.json").write_text(json.dumps(vectors, indent=2) + "\n")
    (ROOT / "model/sample_profile.json").write_text(json.dumps(profile, indent=2) + "\n")
    (ROOT / "model/default_tide.json").write_text(json.dumps(vectors["tide"], indent=2) + "\n")
    print(json.dumps(vectors["sampleProfile"], indent=2), "level", vectors["waterLevel"])
    for t in profile["tasks"]:
        print(f'{t["name"]:22} {t["elevation"]:6.2f}')


if __name__ == "__main__":
    main()
