"""Reference implementation of the Tideline scoring model.

The same maths lives in three places and must agree:
  - this file (spec + data pipeline),
  - backend/supabase/functions/_shared/model.ts (elevation at scan time),
  - Shared/TideModel.swift (water level and forecasts on device).
`model/test_vectors.json` pins all three to the same numbers.

Units
-----
Everything is measured in *doublings of task length* (minutes, log2).
A task's elevation is how many doublings of autonomous-work length an AI needs
before it can do one self-contained unit of that task dependably, plus
premiums for what models are slow to take over (physical work, in-person
trust, accountability, ambiguity). The water level is the same scale applied
to the frontier's measured time horizon. Both are mapped to 0-100, where 100
is one work-year (2,000 h) of autonomous work.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

SCALE_MAX_MINUTES = 2000 * 60  # one work-year of autonomous work = elevation 100
SCALE_DOUBLINGS = math.log2(SCALE_MAX_MINUTES)  # 16.87
POINTS_PER_DOUBLING = 100.0 / SCALE_DOUBLINGS  # ~5.93

# Premiums, in doublings of required horizon.
PREMIUM_PHYSICAL = 7.0
PREMIUM_TRUST = 3.0
PREMIUM_ACCOUNTABILITY = 2.0
PREMIUM_AMBIGUITY = 1.5
BETA_ADJUST = {1.0: -1.0, 0.5: 0.0, 0.0: 2.0}
TIER_ADJUST = {"T0": 0.5, "T1": 0.0, "T2": 0.0, "T3": -0.5, "T4": -1.0}

SHORELINE_MONTHS = 6.0
TREND_SCENARIO = "trend"


@dataclass(frozen=True)
class Scenario:
    id: str
    label: str
    doubling_months: float


@dataclass(frozen=True)
class TideConfig:
    h50_hours: float
    measured_at: str  # ISO date of the measurement
    reliability: float = 0.25  # dependable delegation ~ 1/4 of the 50%-success horizon
    source: str = "METR capability update, 2026-11-20"
    scenarios: tuple[Scenario, ...] = field(
        default_factory=lambda: (
            Scenario("drift", "Drift", 7.0),
            Scenario("trend", "Trend", 3.6),
            Scenario("foom", "FOOM", 1.65),
        )
    )

    def scenario(self, scenario_id: str) -> Scenario:
        for s in self.scenarios:
            if s.id == scenario_id:
                return s
        raise KeyError(scenario_id)


@dataclass(frozen=True)
class TaskFactors:
    """What the LLM reports for one user task (all factors 0..1)."""

    unit_minutes: float
    physical: float = 0.0
    trust: float = 0.0
    accountability: float = 0.0
    ambiguity: float = 0.0
    beta: float | None = None  # Eloundou et al. beta of the matched O*NET task
    automation_tier: str | None = None  # T0..T4 of the matched O*NET task


def clamp(value: float, lo: float = 0.0, hi: float = 100.0) -> float:
    return max(lo, min(hi, value))


def _unit(x: float) -> float:
    return max(0.0, min(1.0, float(x)))


def elevation(f: TaskFactors) -> float:
    doublings = math.log2(max(1.0, f.unit_minutes))
    doublings += PREMIUM_PHYSICAL * _unit(f.physical)
    doublings += PREMIUM_TRUST * _unit(f.trust)
    doublings += PREMIUM_ACCOUNTABILITY * _unit(f.accountability)
    doublings += PREMIUM_AMBIGUITY * _unit(f.ambiguity)
    if f.beta is not None:
        doublings += BETA_ADJUST.get(round(f.beta * 2) / 2, 0.0)
    if f.automation_tier:
        doublings += TIER_ADJUST.get(f.automation_tier, 0.0)
    return round(clamp(POINTS_PER_DOUBLING * doublings), 2)


def water_level(cfg: TideConfig) -> float:
    minutes = max(1.0, cfg.h50_hours * 60.0 * cfg.reliability)
    return round(clamp(POINTS_PER_DOUBLING * math.log2(minutes)), 2)


def level_at(cfg: TideConfig, months: float, scenario_id: str) -> float:
    s = cfg.scenario(scenario_id)
    return clamp(water_level(cfg) + POINTS_PER_DOUBLING * months / s.doubling_months)


def months_until_flood(cfg: TideConfig, elev: float, scenario_id: str) -> float:
    """Negative = already underwater (months since it flooded on this trend)."""
    s = cfg.scenario(scenario_id)
    return (elev - water_level(cfg)) / POINTS_PER_DOUBLING * s.doubling_months


def underwater_share(tasks: list[tuple[float, float]], level: float) -> float:
    """tasks = [(elevation, hours_per_week)]; returns hours-weighted share 0..1."""
    total = sum(h for _, h in tasks)
    if total <= 0:
        return 0.0
    return sum(h for e, h in tasks if e < level) / total


def horizon_months(cfg: TideConfig, tasks: list[tuple[float, float]], scenario_id: str = TREND_SCENARIO) -> float | None:
    """Months until more than half the week is underwater. 0 if it already is; None if never (all 100)."""
    total = sum(h for _, h in tasks)
    if total <= 0:
        return None
    acc = 0.0
    for e, h in sorted(tasks):
        acc += h
        if acc / total > 0.5:
            return max(0.0, months_until_flood(cfg, e, scenario_id))
    return None


def status(cfg: TideConfig, elev: float, is_summit: bool) -> str:
    m = months_until_flood(cfg, elev, TREND_SCENARIO)
    if m <= 0:
        return "underwater"
    if m <= SHORELINE_MONTHS:
        return "shoreline"
    return "summit" if is_summit else "high_ground"
