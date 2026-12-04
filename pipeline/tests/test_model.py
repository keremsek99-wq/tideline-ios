import json
import math
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

import make_fixtures  # noqa: E402
import tideline_model as m  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[2]


def test_committed_fixtures_match_model():
    vectors, profile = make_fixtures.build()
    assert json.loads((ROOT / "model/test_vectors.json").read_text()) == json.loads(json.dumps(vectors))
    assert json.loads((ROOT / "model/sample_profile.json").read_text()) == json.loads(json.dumps(profile))


def test_scale():
    assert math.isclose(m.POINTS_PER_DOUBLING * m.SCALE_DOUBLINGS, 100.0)
    assert m.elevation(m.TaskFactors(m.SCALE_MAX_MINUTES)) == 100.0
    assert m.elevation(m.TaskFactors(0.1)) == 0.0


def test_one_doubling_raises_water_one_step():
    cfg = make_fixtures.DEFAULT_TIDE
    trend = cfg.scenario("trend").doubling_months
    assert math.isclose(m.level_at(cfg, trend, "trend") - m.water_level(cfg), m.POINTS_PER_DOUBLING, rel_tol=1e-9)


def test_premiums_only_raise_ground():
    base = m.elevation(m.TaskFactors(120))
    assert m.elevation(m.TaskFactors(120, physical=1)) > base
    assert m.elevation(m.TaskFactors(120, trust=1)) > base
    assert m.elevation(m.TaskFactors(120, beta=1.0)) < base


def test_horizon_is_zero_when_already_half_under():
    cfg = make_fixtures.DEFAULT_TIDE
    assert m.horizon_months(cfg, [(10, 30), (90, 10)], "trend") == 0.0


def test_status_bands():
    cfg = make_fixtures.DEFAULT_TIDE
    level = m.water_level(cfg)
    assert m.status(cfg, level - 1, False) == "underwater"
    assert m.status(cfg, level + 1, False) == "shoreline"
    assert m.status(cfg, 95, True) == "summit"
    assert m.status(cfg, 95, False) == "high_ground"
