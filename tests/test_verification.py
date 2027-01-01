from pathlib import Path
import json
import math
import re
import xml.etree.ElementTree as ET

import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[1]
T = ROOT / "outputs" / "tables"
RAW = ROOT / "data" / "raw"
README = (ROOT / "README.md").read_text(encoding="utf-8")
S = json.loads((T / "pipeline_summary.json").read_text(encoding="utf-8"))
TESTS = ["Colonoscopy", "Cystoscopy", "Lower Endoscopy", "Upper Endoscopy",
         "Barium Studies", "CT", "MRI", "Ultrasound"]


def table(name):
    return pd.read_csv(T / f"{name}.csv")


@pytest.fixture(scope="module")
def raw():
    if not (RAW / "board.csv").exists():
        pytest.skip("Raw data not downloaded; run scripts/download_data.py")
    return {name: pd.read_csv(RAW / f"{name}.csv") for name in
            ["board", "scotland", "activity_board", "activity_scotland"]}


def initial_day(band):
    match = re.match(r"(\d+)", band)
    return int(match.group(1)) if match else None


def test_latest_headline_matches_published_national_data(raw):
    s = raw["scotland"]
    x = s[(s.MonthEnding == 20261031) & s.DiagnosticTestDescription.isin(TESTS)]
    assert int(x.NumberOnList.sum()) == S["total_waiting"] == 111036
    overdue = x[x.WaitingTime.map(lambda b: initial_day(b) is not None and initial_day(b) >= 43)]
    assert int(overdue.NumberOnList.sum()) == S["over_6_weeks"] == 33228
    long = x[x.WaitingTime == "365 days and over"]
    assert int(long.NumberOnList.sum()) == S["over_1_year"] == 615
    assert set(long.loc[long.NumberOnList > 0, "DiagnosticTestType"]) == {"Endoscopy"}
    near = x[x.WaitingTime.isin(["29-35 days", "36-42 days"])]
    assert int(near.NumberOnList.sum()) == S["near_breach"]


def test_every_month_and_test_reconciles(raw):
    s = raw["scotland"]
    x = s[s.DiagnosticTestDescription.isin(TESTS)]
    expected = x.groupby("MonthEnding").NumberOnList.sum()
    actual = table("kpi_national_month")
    actual["key"] = pd.to_datetime(actual.month_end).dt.strftime("%Y%m%d").astype(int)
    actual = actual.set_index("key")
    assert len(actual) == len(expected) == 92
    for month, value in expected.items():
        assert actual.loc[month, "total_waiting"] == value
    for month in [20200331, 20200430]:
        assert pd.isna(actual.loc[month, "over_6_weeks"])
    assert actual.loc[:20200831, "over_1_year"].isna().all()
    assert actual.loc[20200930:, "over_1_year"].notna().all()

    latest = x[x.MonthEnding == 20261031].groupby("DiagnosticTestDescription").NumberOnList.sum()
    by_test = table("kpi_by_test").set_index("test")
    assert set(by_test.index) == set(TESTS)
    for test, value in latest.items():
        assert by_test.loc[test, "total_waiting"] == value


def test_activity_and_flow(raw):
    a = raw["activity_scotland"]
    x = a[(a.WaitingTime == "Total") & a.DiagnosticTestDescription.isin(TESTS)]
    current = x[x.Month.between(20251130, 20261031)].NumberOnList.sum()
    previous = x[x.Month.between(20241130, 20251031)].NumberOnList.sum()
    assert current == S["completed_12m"]
    assert previous == S["completed_prev_12m"]
    assert S["previous_year_total"] + S["implied_net_inflow_12m"] - current == S["total_waiting"]
    svc = table("kpi_service")
    assert ((svc.total_prev_year + svc.implied_net_inflow_12m - svc.completed_12m)
            == svc.total_waiting).all()


def test_decomposition_adds_up():
    d = table("rate_decomposition")
    change = S["over_6_weeks"] / S["total_waiting"] * 100 - S["previous_year_over_6_weeks"] / S["previous_year_total"] * 100
    assert (d.within_test_pp + d.mix_pp).sum() == pytest.approx(change, abs=0.002)
    assert d.total_change_pp.sum() == pytest.approx(change, abs=0.002)


def test_capacity_scenarios_recompute():
    svc = table("kpi_service").set_index(["geo", "test"])
    c = table("capacity_scenarios")
    assert len(c) == len(svc) * 3 == 360
    for r in c.itertuples():
        s = svc.loc[(r.geo, r.test)]
        stable = math.ceil(s.over_6_weeks / r.horizon_months)
        increase = max(0, (s.over_6_weeks - s.over_6_weeks_3m_before) / 3)
        assert r.stable_extra_per_month == stable
        assert r.pressure_extra_per_month in {math.ceil(s.over_6_weeks / r.horizon_months + increase - 1e-6),
                                              math.ceil(s.over_6_weeks / r.horizon_months + increase + 1e-6)}
        assert r.pressure_extra_per_month >= r.stable_extra_per_month
    summary = table("capacity_scenario_summary").set_index("horizon_months")
    for h in [3, 6, 12]:
        assert summary.loc[h, "stable_extra_per_month"] == c.loc[c.horizon_months == h, "stable_extra_per_month"].sum()


def test_review_cases_cover_long_waits_and_first_tranche():
    svc = table("kpi_service")
    cases = table("proposed_review_cases")
    keys = set(zip(cases.geo, cases.test))
    for r in svc.itertuples():
        if r.over_1_year > 0 or r.review_tranche == "1 - First review tranche":
            assert (r.geo, r.test) in keys
    tr = table("review_tranches")
    assert tr.over_6_weeks.sum() == S["over_6_weeks"]
    assert tr.services.sum() == 120
    assert tr.iloc[0].share_of_over_6_weeks_pct >= 50
    first = svc[svc.review_tranche == "1 - First review tranche"]
    assert (first.over_6_weeks.sum() - first.over_6_weeks.min()) < 0.5 * S["over_6_weeks"]


def test_bi_model_integrity():
    bi = ROOT / "outputs" / "bi"
    f = pd.read_csv(bi / "bi_fact_board_test_month.csv")
    b = pd.read_csv(bi / "bi_dim_board.csv")
    t = pd.read_csv(bi / "bi_dim_test.csv")
    m = pd.read_csv(bi / "bi_dim_month.csv")
    assert not f.duplicated(["month_end", "board_code", "test"]).any()
    assert b.board_code.is_unique and t.test.is_unique and m.month_end.is_unique
    assert set(f.board_code) == set(b.board_code)
    assert set(f.test) == set(t.test) == set(TESTS)
    assert set(f.month_end) == set(m.month_end)
    assert len(f) == S["fact_wait"]


def test_critical_quality_checks():
    dq = table("dq_checks")
    assert (dq.loc[dq.severity == "fail", "failing_rows"] == 0).all()
    rec = table("reconciliation_summary")
    assert (rec.mismatched_rows == 0).all()
    assert (rec.matched_rows + rec.unavailable_rows == rec.compared_rows).all()


def test_readme_quotes_summary():
    for key in ["total_waiting", "within_6_weeks", "over_6_weeks", "over_1_year",
                "previous_year_over_6_weeks", "completed_12m", "implied_net_inflow_12m", "near_breach"]:
        assert f"{S[key]:,}" in README, key
    for key in ["over_6_weeks_pct", "yoy_over_6_change_pct", "previous_year_over_6_weeks_pct"]:
        assert f"{S[key]:.2f}%" in README, key


def test_local_links_exist():
    docs = [ROOT / "README.md"] + sorted((ROOT / "docs").glob("*.md")) + [ROOT / "data/reference/ATTRIBUTION.md"]
    for doc in docs:
        text = doc.read_text(encoding="utf-8")
        for target in re.findall(r"\]\(([^)#]+)(?:#[^)]*)?\)", text):
            if target.startswith(("http://", "https://")):
                continue
            assert (doc.parent / target).exists(), f"{doc.name}: broken link {target}"


def test_charts_and_bpmn_parse():
    charts = sorted((ROOT / "outputs/charts").glob("*.svg"))
    assert len(charts) == 6
    for svg in charts:
        assert ET.parse(svg).getroot().tag.endswith("svg")
        assert svg.name in README
    root = ET.parse(ROOT / "docs/to_be_diagnostic_review.bpmn").getroot()
    ns = {"bpmn": "http://www.omg.org/spec/BPMN/20100524/MODEL"}
    assert root.findall(".//bpmn:userTask", ns)
    ids = [e.attrib["id"] for e in root.iter() if "id" in e.attrib]
    assert len(ids) == len(set(ids))
    for flow in root.findall(".//bpmn:sequenceFlow", ns):
        assert flow.attrib["sourceRef"] in ids and flow.attrib["targetRef"] in ids


def test_checksum_verification_rejects_changed_file(tmp_path):
    import sys
    sys.path.insert(0, str(ROOT / "scripts"))
    from download_data import verify_file
    p = tmp_path / "changed.csv"
    p.write_text("a\n1\n", encoding="utf-8")
    with pytest.raises(SystemExit, match="Checksum mismatch"):
        verify_file(p, {"sha256": "0" * 64, "rows": 1})


def test_no_secrets():
    pattern = re.compile(r"(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|password\s*=|api[_-]?key\s*=)", re.I)
    for path in ROOT.rglob("*"):
        if path.is_file() and ".git" not in path.relative_to(ROOT).parts and path.name != "test_verification.py" and path.suffix in {".md", ".py", ".sql", ".csv", ".json", ".txt", ".bpmn"}:
            assert not pattern.search(path.read_text(encoding="utf-8", errors="ignore")), path
