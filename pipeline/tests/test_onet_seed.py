import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

import build_onet_seed as seed  # noqa: E402

ROWS = [
    {"O*NET-SOC Code": "11-2021.00", "Task ID": "8823.0", "Task": "Develop  pricing\n strategies.",
     "Task Type": "Core", "Title": "Marketing Managers", "beta": "0.5", "gpt4_automation": "T2"},
    {"O*NET-SOC Code": "11-2021.00", "Task ID": "8823.0", "Task": "Duplicate row",
     "Task Type": "Core", "Title": "Marketing Managers", "beta": "1.0", "gpt4_automation": "T3"},
    {"O*NET-SOC Code": "47-2031.00", "Task ID": "x", "Task": "Bad id", "Task Type": "", "Title": "Carpenters",
     "beta": "0.0", "gpt4_automation": "T0"},
    {"O*NET-SOC Code": "47-2031.00", "Task ID": "100.0", "Task": "Build frames.", "Task Type": "",
     "Title": "Carpenters", "beta": "", "gpt4_automation": "??"},
]


def test_build_dedupes_and_cleans():
    occ, tasks = seed.build(ROWS)
    assert [o["soc_code"] for o in occ] == ["11-2021.00", "47-2031.00"]
    assert len(tasks) == 2
    first = tasks[0]
    assert first["task"] == "Develop pricing strategies."
    assert first["beta"] == 0.5 and first["automation_tier"] == "T2"
    carpenter = tasks[1]
    assert carpenter["beta"] is None and carpenter["automation_tier"] is None and carpenter["task_type"] is None
