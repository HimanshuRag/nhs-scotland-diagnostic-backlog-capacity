#!/usr/bin/env python3
"""Build diagnostic backlog KPIs, capacity scenarios, charts and BI extracts."""
from __future__ import annotations

import json
from pathlib import Path

import duckdb
import matplotlib
matplotlib.use("Agg")
import matplotlib.dates as mdates
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from download_data import MANIFEST, RAW, ROOT, verify_file

OUT = ROOT / "outputs"
TABLES = OUT / "tables"
CHARTS = OUT / "charts"
BI = OUT / "bi"


def read_lookup(name: str) -> pd.DataFrame:
    path = RAW / name
    try:
        return pd.read_csv(path, dtype=str, encoding="utf-8-sig")
    except UnicodeDecodeError:
        return pd.read_csv(path, dtype=str, encoding="cp1252", encoding_errors="replace")


def load(con: duckdb.DuckDBPyConnection) -> None:
    for dataset, names in [("wait", ["board", "scotland"]), ("activity", ["activity_board", "activity_scotland"])]:
        frames = []
        for name in names:
            df = pd.read_csv(RAW / f"{name}.csv", dtype=str, keep_default_na=False, encoding="utf-8-sig")
            date_col = "MonthEnding" if dataset == "wait" else "Month"
            geo_col = "HBT" if name in ("board", "activity_board") else "Country"
            expected = {date_col, geo_col, "DiagnosticTestType", "DiagnosticTestDescription", "WaitingTime", "NumberOnList", "NumberOnListQF"}
            if set(df.columns) != expected:
                raise SystemExit(f"Unexpected columns in {name}.csv: {list(df.columns)}")
            frames.append(pd.DataFrame({
                "source": "scotland" if geo_col == "Country" else "board",
                "month_end": pd.to_datetime(df[date_col], format="%Y%m%d"),
                "geo": df[geo_col],
                "test_group": df["DiagnosticTestType"],
                "test": df["DiagnosticTestDescription"],
                "band": df["WaitingTime"],
                "n": pd.to_numeric(df["NumberOnList"].replace("", np.nan)),
                "qualifier": df["NumberOnListQF"],
            }))
        combined = pd.concat(frames, ignore_index=True)
        con.register("loaded", combined)
        con.execute(f"""CREATE OR REPLACE TABLE raw_{dataset} AS
            SELECT source, CAST(month_end AS DATE) AS month_end, geo, test_group, test, band,
                   CAST(n AS DOUBLE) AS n, qualifier FROM loaded""")
        con.unregister("loaded")

    hb = read_lookup("health_boards.csv")
    sb = read_lookup("special_boards.csv")
    boards = pd.concat([
        pd.DataFrame({"board_code": hb["HB"], "board_name": hb["HBName"], "board_type": "Territorial health board"}),
        pd.DataFrame({"board_code": sb["SHB"], "board_name": sb["SHBName"].str.replace("\u00a0", " ", regex=False), "board_type": "Special board or national facility"}),
    ], ignore_index=True)
    used = {r[0] for r in con.execute("SELECT DISTINCT geo FROM raw_wait WHERE source='board' UNION SELECT DISTINCT geo FROM raw_activity WHERE source='board'").fetchall()}
    boards = boards[boards.board_code.isin(used)].drop_duplicates("board_code").sort_values("board_code")
    con.register("boards_loaded", boards)
    con.execute("CREATE OR REPLACE TABLE dim_board AS SELECT * FROM boards_loaded")
    con.unregister("boards_loaded")


def save(fig: plt.Figure, name: str) -> None:
    fig.savefig(CHARTS / name, format="svg", bbox_inches="tight", metadata={"Date": None})
    plt.close(fig)


def make_charts(con: duckdb.DuckDBPyConnection) -> None:
    plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "axes.spines.top": False,
                         "axes.spines.right": False, "svg.hashsalt": "nhs-scotland-diagnostics"})
    q = lambda sql: con.execute(sql).df()
    m = q("SELECT * FROM kpi_national_month ORDER BY month_end")
    m["month_end"] = pd.to_datetime(m.month_end)

    fig, ax = plt.subplots(figsize=(10, 4.8))
    ax.plot(m.month_end, m.total_waiting, label="All ongoing waits", color="#1f4e79", lw=2)
    ax.plot(m.month_end, m.over_6_weeks, label="Over 6 weeks", color="#c0504d", lw=2)
    ax.plot(m.month_end, m.over_1_year, label="365 days or more", color="#e69f00", lw=2)
    ax.xaxis.set_major_locator(mdates.YearLocator())
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%Y"))
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda x, _: f"{x:,.0f}"))
    ax.set(title="NHS Scotland: ongoing waits for eight key diagnostic tests", ylabel="Month-end waits")
    ax.grid(axis="y", alpha=.25); ax.legend(frameon=False)
    fig.text(.01, -.02, "Age breakdown unavailable in March and April 2020; waits of 365+ days reported separately from September 2020.", fontsize=8)
    save(fig, "01_national_backlog_trend.svg")

    t = q("SELECT * FROM kpi_by_test ORDER BY over_6_weeks_prev_year + over_6_weeks, test")
    fig, ax = plt.subplots(figsize=(10, 5))
    y = np.arange(len(t))
    ax.barh(y+.19, t.over_6_weeks_prev_year, height=.38, label="October 2025", color="#9db7d5")
    ax.barh(y-.19, t.over_6_weeks, height=.38, label="October 2026", color="#1f4e79")
    ax.set_yticks(y, t.test)
    ax.set(title="Ongoing waits over six weeks by diagnostic test", xlabel="Month-end waits over 6 weeks")
    ax.legend(frameon=False); ax.grid(axis="x", alpha=.25)
    save(fig, "02_overdue_by_test.svg")

    b = q("SELECT * FROM kpi_by_board WHERE total_waiting>0 ORDER BY over_6_weeks, board_name")
    fig, ax = plt.subplots(figsize=(10, 5.8))
    ax.barh(b.board_name, b.over_6_weeks, color="#1f4e79")
    for i, r in enumerate(b.itertuples()):
        ax.text(r.over_6_weeks + max(b.over_6_weeks)*.01, i, f"{int(r.over_6_weeks):,} ({r.over_6_weeks_pct:.1f}%)", va="center", fontsize=8)
    ax.set_xlim(0, max(b.over_6_weeks)*1.2)
    ax.set(title="October 2026: overdue waits by treating board", xlabel="Waits over 6 weeks; label shows share of the board's ongoing waits")
    save(fig, "03_overdue_by_board.svg")

    s = q("SELECT * FROM kpi_service WHERE over_6_weeks>0 ORDER BY backlog_rank")
    fig, ax = plt.subplots(figsize=(10, 4.8))
    ax.plot(s.backlog_rank, s.cumulative_share_pct, marker="o", ms=3, color="#1f4e79")
    for v in [50, 80]:
        ax.axhline(v, color="#c0504d", ls="--", lw=1)
        ax.text(len(s), v-4, f"{v}%", ha="right", color="#c0504d")
    ax.set(title="Concentration of overdue waits across board-test services", xlabel="Services ranked by number of waits over 6 weeks", ylabel="Cumulative share of overdue waits (%)", ylim=(0,103))
    ax.grid(alpha=.25)
    save(fig, "04_service_concentration.svg")

    f = m[m.completed.notna()].copy()
    fig, ax = plt.subplots(figsize=(10, 4.8))
    ax.plot(f.month_end, f.completed, label="Completed tests", color="#1f4e79", lw=2)
    ax.plot(f.month_end, f.implied_net_inflow, label="Implied net inflow", color="#e69f00", lw=1.7)
    ax.xaxis.set_major_locator(mdates.MonthLocator(interval=3))
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%b %Y"))
    ax.set(title="Completed tests and implied net inflow", ylabel="Tests / waits per month")
    ax.tick_params(axis="x", rotation=30); ax.grid(axis="y", alpha=.25); ax.legend(frameon=False)
    fig.text(.01, -.02, "Implied net inflow = closing waiting list - opening waiting list + completed tests; it is not a recorded referral count.", fontsize=8)
    save(fig, "05_activity_and_inflow.svg")

    c = q("SELECT * FROM capacity_by_test ORDER BY stable_extra_per_month, test")
    fig, ax = plt.subplots(figsize=(10, 5))
    y=np.arange(len(c))
    ax.barh(y+.19,c.stable_extra_per_month,height=.38,color="#1f4e79",label="Stable-flow scenario")
    ax.barh(y-.19,c.pressure_extra_per_month,height=.38,color="#c0504d",label="Pressure scenario")
    ax.set_yticks(y,c.test)
    ax.set(title="Illustrative additional tests per month: six-month clearance scenario",xlabel="Additional tests per month")
    ax.legend(frameon=False); ax.grid(axis="x",alpha=.25)
    save(fig,"06_capacity_scenarios.svg")


def pct_change(a: float, b: float) -> float:
    return round(100.0*(a-b)/b, 2)


def clean(v):
    if isinstance(v, (np.integer,)): return int(v)
    if isinstance(v, (np.floating, float)):
        return None if not np.isfinite(v) else round(float(v), 2)
    if isinstance(v, pd.Timestamp): return v.strftime("%Y-%m-%d")
    return v


def main() -> None:
    for d in [TABLES, CHARTS, BI]: d.mkdir(parents=True, exist_ok=True)
    manifest=json.loads(MANIFEST.read_text(encoding="utf-8"))
    for meta in manifest["files"]:
        verify_file(RAW/meta["file"],meta)

    db=OUT/"diagnostics.duckdb"
    if db.exists(): db.unlink()
    con=duckdb.connect(str(db))
    load(con)
    for path in sorted((ROOT/"sql").glob("*.sql")):
        print(f"Running {path.name}")
        con.execute(path.read_text(encoding="utf-8"))
        if path.name.startswith("01_"):
            bad=con.execute("SELECT check_name, failing_rows FROM dq_checks WHERE severity='fail' AND failing_rows>0").fetchall()
            dq=con.execute("SELECT * FROM dq_checks").df()
            dq.to_csv(TABLES/"dq_checks.csv",index=False)
            if bad:
                con.close()
                raise SystemExit(f"Critical data-quality checks failed: {bad}")

    tables=["dq_checks","reconciliation_summary","kpi_national_month","kpi_service","kpi_by_test",
            "kpi_by_board","kpi_by_group","rate_decomposition","capacity_scenarios",
            "capacity_scenario_summary","capacity_by_test","review_tranches","peer_benchmarks",
            "proposed_review_cases"]
    for name in tables:
        df=con.execute(f"SELECT * FROM {name}").df()
        df.to_csv(TABLES/f"{name}.csv",index=False,date_format="%Y-%m-%d")

    con.execute("SELECT * FROM dim_board ORDER BY board_code").df().to_csv(BI/"bi_dim_board.csv",index=False)
    con.execute("SELECT * FROM dim_test ORDER BY test_order").df().to_csv(BI/"bi_dim_test.csv",index=False)
    con.execute("""SELECT DISTINCT month_end, year(month_end) AS year, month(month_end) AS month_number,
                   strftime(month_end,'%Y-%m') AS year_month
                   FROM fact_wait ORDER BY month_end""").df().to_csv(BI/"bi_dim_month.csv",index=False)
    con.execute("""SELECT w.month_end,w.geo AS board_code,w.test,w.total_waiting,w.age_available,
                          w.within_6_weeks,w.near_breach,w.over_6_weeks,w.over_13_weeks,w.over_1_year,
                          w.series_break,a.completed,a.completed_within_6_weeks,a.completed_over_6_weeks
                   FROM fact_wait w LEFT JOIN fact_activity a USING(month_end,geo,test)
                   ORDER BY w.month_end,w.geo,w.test""").df().to_csv(BI/"bi_fact_board_test_month.csv",index=False)
    con.execute("SELECT * FROM kpi_service ORDER BY backlog_rank").df().to_csv(BI/"bi_service_latest.csv",index=False)

    q=lambda sql: con.execute(sql).df()
    p=q("SELECT * FROM analysis_params").iloc[0]
    m=q("SELECT * FROM kpi_national_month ORDER BY month_end").set_index("month_end")
    cur=m.loc[p.latest]; prev=m.loc[p.previous_year]; last=m.loc[p.previous_month]
    window=m.loc[p.current_activity_start:p.latest]
    old=m.loc[p.previous_activity_start:p.previous_year]
    dec=q("SELECT SUM(within_test_pp) w, SUM(mix_pp) x, SUM(total_change_pp) t FROM rate_decomposition").iloc[0]
    dq=q("SELECT * FROM dq_checks")
    counts={}
    for name in ["raw_wait","raw_activity","fact_wait"]:
        counts[name]=int(con.execute(f"SELECT COUNT(*) FROM {name}").fetchone()[0])

    summary={
      "first_month":str(m.index.min().date()),"latest_month":str(p.latest.date()),
      "months":len(m),"boards":int(con.execute("SELECT COUNT(*) FROM dim_board").fetchone()[0]),
      "tests":int(con.execute("SELECT COUNT(*) FROM dim_test").fetchone()[0]),
      **counts,
      "total_waiting":int(cur.total_waiting),"within_6_weeks":int(cur.within_6_weeks),
      "over_6_weeks":int(cur.over_6_weeks),"over_6_weeks_pct":round(float(cur.over_6_weeks_pct),2),
      "near_breach":int(cur.near_breach),"over_13_weeks":int(cur.over_13_weeks),"over_1_year":int(cur.over_1_year),
      "previous_year_total":int(prev.total_waiting),"previous_year_over_6_weeks":int(prev.over_6_weeks),
      "previous_year_over_6_weeks_pct":round(float(prev.over_6_weeks_pct),2),
      "previous_year_over_1_year":int(prev.over_1_year),
      "yoy_total_change_pct":pct_change(cur.total_waiting,prev.total_waiting),
      "yoy_over_6_change_pct":pct_change(cur.over_6_weeks,prev.over_6_weeks),
      "yoy_over_1_year_change_pct":pct_change(cur.over_1_year,prev.over_1_year),
      "previous_month_over_6_weeks":int(last.over_6_weeks),
      "month_over_6_change":int(cur.over_6_weeks-last.over_6_weeks),
      "peak_over_6_month":str(m.over_6_weeks.idxmax().date()),"peak_over_6_weeks":int(m.over_6_weeks.max()),
      "completed_12m":int(window.completed.sum()),"completed_prev_12m":int(old.completed.sum()),
      "completed_yoy_change_pct":pct_change(window.completed.sum(),old.completed.sum()),
      "implied_net_inflow_12m":int(window.implied_net_inflow.sum()),
      "completed_within_6_weeks_12m":int(window.completed_within_6_weeks.sum()),
      "completed_within_6_weeks_12m_pct":round(100*float(window.completed_within_6_weeks.sum())/float(window.completed.sum()),2),
      "within_test_pp":round(float(dec.w),2),"mix_pp":round(float(dec.x),2),
      "rate_change_pp":round(float(dec.t),2),
      "review_cases":int(con.execute("SELECT COUNT(*) FROM proposed_review_cases").fetchone()[0]),
      "long_wait_services":int(con.execute("SELECT COUNT(*) FROM kpi_service WHERE over_1_year>0").fetchone()[0]),
      "critical_dq_failures":int(dq.loc[dq.severity=="fail","failing_rows"].sum()),
    }
    summary={k:clean(v) for k,v in summary.items()}
    (TABLES/"pipeline_summary.json").write_text(json.dumps(summary,indent=2)+chr(10),encoding="utf-8")
    make_charts(con)
    con.close()
    print(json.dumps(summary,indent=2))


if __name__=="__main__":
    main()
