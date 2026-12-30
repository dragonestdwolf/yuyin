#!/usr/bin/env python3
"""Yuyin nightly slow-track distillation CLI (stdlib only).

Subcommands:
  export --date YYYY-MM-DD [--out path] [--db path]
      Read-only export of daily voice scenes, Antigravity sessions,
      existing day_ai, focus topics, and recent 7-day sparks as JSON.

  apply --date YYYY-MM-DD --in path [--model nightly:pro] [--dry-run] [--db path]
      Validate and atomically write nightly distillation results into yuyin.db.
"""
import argparse
import datetime
import hashlib
import json
import os
import sqlite3
import sys
import time

DEFAULT_DB = os.path.join(os.environ.get("YUYIN_DATA", os.path.expanduser("~/.yuyin")), "yuyin.db")
CONF_HIDE = 0.5
SEG_GAP_MS = 120_000
SPARK_HI = 0.75


def parse_date(date_str: str) -> datetime.date:
    try:
        return datetime.datetime.strptime(date_str, "%Y-%m-%d").date()
    except ValueError as exc:
        raise SystemExit(f"Invalid --date {date_str!r}: expected YYYY-MM-DD") from exc


def day_bounds(date_str: str):
    d = datetime.datetime.strptime(date_str, "%Y-%m-%d")
    return int(d.timestamp() * 1000), int((d + datetime.timedelta(days=1)).timestamp() * 1000)


def clock_of(ms: int) -> str:
    return datetime.datetime.fromtimestamp(ms / 1000).strftime("%H:%M")


def scene_sig(rows) -> str:
    return hashlib.sha1(
        "|".join(f"{r[0]}:{r[3]}:{r[4]}" for r in rows if r[6] is None or r[6] >= CONF_HIDE).encode()
    ).hexdigest()[:16]


def load_focus_topics(db_path: str):
    cfg_path = os.path.join(os.path.dirname(os.path.abspath(db_path)), "config.json")
    try:
        with open(cfg_path, encoding="utf-8") as f:
            cfg = json.load(f)
    except (OSError, ValueError):
        return []
    topics = (cfg.get("focus") or {}).get("topics") or []
    return [str(t.get("label")).strip() for t in topics if isinstance(t, dict) and t.get("on", True) and t.get("label")]


def table_columns(conn: sqlite3.Connection, table: str) -> set:
    return {r[1] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()}


def open_ro(db_path: str) -> sqlite3.Connection:
    if not os.path.exists(db_path):
        raise SystemExit(f"Database not found: {db_path}")
    conn = sqlite3.connect(f"file:{os.path.abspath(db_path)}?mode=ro", uri=True, timeout=10)
    conn.execute("PRAGMA busy_timeout=5000")
    return conn


def cmd_export(args):
    day = parse_date(args.date)
    date_str = day.isoformat()
    da, db_ = day_bounds(date_str)
    conn = open_ro(args.db)
    try:
        focus_topics = load_focus_topics(args.db)

        # Load private label spans so we never export private voice lines.
        private_spans = []
        if table_columns(conn, "labels"):
            private_spans = conn.execute(
                "select a_ms, b_ms from labels where private=1 and b_ms>? and a_ms<?",
                (da, db_),
            ).fetchall()

        def is_private(a_ms: int, b_ms: int) -> bool:
            return any(pa < b_ms and pb > a_ms for pa, pb in private_spans)

        # Existing scene_sum rows for the day
        sum_map = {}
        for a_ms, b_ms, sig, body, model, created_ms in conn.execute(
            "select a_ms, b_ms, sig, body, model, created_ms from scene_sum where day=? order by a_ms",
            (date_str,),
        ).fetchall():
            try:
                parsed_body = json.loads(body) if body else None
            except ValueError:
                parsed_body = None
            sum_map[a_ms] = {
                "a_ms": a_ms,
                "b_ms": b_ms,
                "sig": sig,
                "body": parsed_body,
                "model": model,
                "created_ms": created_ms,
            }

        # Antigravity sessions for the day
        ag_rows = conn.execute(
            "select id, a_ms, b_ms, title, turns, chars, sig from ag_sessions where day=? order by a_ms",
            (date_str,),
        ).fetchall()
        ag_a_set = {r[1] for r in ag_rows}
        ag_sessions = []
        for sid, a_ms, b_ms, title, turns, chars, sig in ag_rows:
            lrows = conn.execute(
                "select t_ms, role, text from ag_lines where session_id=? order by t_ms, id",
                (sid,),
            ).fetchall()
            lines = [
                {"t": clock_of(t_ms), "t_ms": t_ms, "role": role, "text": text}
                for t_ms, role, text in lrows
            ]
            existing = sum_map.get(a_ms)
            ag_sessions.append({
                "id": sid,
                "a_ms": a_ms,
                "b_ms": b_ms,
                "sig": sig,
                "turns": turns,
                "title": title,
                "existing_sum": existing["body"] if existing else None,
                "existing_model": existing["model"] if existing else None,
                "lines": lines,
            })

        # Voice scenes: existing non-AG scene_sum entries + uncovered utt clusters
        voice_scenes = []
        covered_spans = []
        for a_ms, item in sorted(sum_map.items()):
            if a_ms in ag_a_set:
                continue
            b_ms = item["b_ms"]
            if is_private(a_ms, b_ms):
                continue
            urows = conn.execute(
                "select id, start_ms, end_ms, text, who, spk, conf from utt where start_ms>=? and start_ms<? order by start_ms, id",
                (a_ms, b_ms),
            ).fetchall()
            clear = [r for r in urows if r[6] is None or r[6] >= CONF_HIDE]
            sig = scene_sig(urows) if urows else item["sig"]
            lines = [
                {
                    "t": clock_of(r[1]),
                    "t_ms": r[1],
                    "who": "我" if r[4] == "me" else ("别人" if r[4] == "other" else ""),
                    "text": r[3],
                }
                for r in clear
            ]
            voice_scenes.append({
                "a_ms": a_ms,
                "b_ms": b_ms,
                "sig": sig,
                "existing_sum": item["body"],
                "existing_model": item["model"],
                "lines": lines,
            })
            covered_spans.append((a_ms, b_ms))

        # Supplement uncovered voice utterances clustered by SEG_GAP_MS
        all_utts = conn.execute(
            "select id, start_ms, end_ms, text, who, spk, conf from utt where start_ms>=? and start_ms<? order by start_ms, id",
            (da, db_),
        ).fetchall()
        uncovered = [
            r for r in all_utts
            if not any(ca <= r[1] < cb for ca, cb in covered_spans)
        ]
        if uncovered:
            clusters = [[uncovered[0]]]
            for r in uncovered[1:]:
                if r[1] - clusters[-1][-1][2] > SEG_GAP_MS:
                    clusters.append([r])
                else:
                    clusters[-1].append(r)
            for cl in clusters:
                a_ms, b_ms = cl[0][1], cl[-1][2]
                if is_private(a_ms, b_ms):
                    continue
                clear = [r for r in cl if r[6] is None or r[6] >= CONF_HIDE]
                chars = sum(len(r[3] or "") for r in clear)
                if len(clear) < 3 or chars < 30:
                    continue
                voice_scenes.append({
                    "a_ms": a_ms,
                    "b_ms": b_ms,
                    "sig": scene_sig(cl),
                    "existing_sum": None,
                    "existing_model": None,
                    "lines": [
                        {
                            "t": clock_of(r[1]),
                            "t_ms": r[1],
                            "who": "我" if r[4] == "me" else ("别人" if r[4] == "other" else ""),
                            "text": r[3],
                        }
                        for r in clear
                    ],
                })
        voice_scenes.sort(key=lambda x: x["a_ms"])

        # Existing day_ai
        day_ai_cols = table_columns(conn, "day_ai")
        if "model" in day_ai_cols:
            row = conn.execute(
                "select sig, body, created_ms, model from day_ai where day=?", (date_str,)
            ).fetchone()
            existing_day_ai = (
                {
                    "sig": row[0],
                    "body": json.loads(row[1]) if row[1] else None,
                    "created_ms": row[2],
                    "model": row[3],
                }
                if row else None
            )
        else:
            row = conn.execute(
                "select sig, body, created_ms from day_ai where day=?", (date_str,)
            ).fetchone()
            existing_day_ai = (
                {
                    "sig": row[0],
                    "body": json.loads(row[1]) if row[1] else None,
                    "created_ms": row[2],
                    "model": None,
                }
                if row else None
            )

        # Recent 7 days sparks
        start_7d = (day - datetime.timedelta(days=6)).isoformat()
        spark_rows = conn.execute(
            """select id, day, a_ms, t_ms, topic, title, quote, conf, status, saved, origin
               from sparks where day>=? and day<=? order by day desc, t_ms desc""",
            (start_7d, date_str),
        ).fetchall()
        recent_sparks = [
            {
                "id": r[0],
                "day": r[1],
                "a_ms": r[2],
                "t_ms": r[3],
                "topic": r[4],
                "title": r[5],
                "quote": r[6],
                "conf": r[7],
                "status": r[8],
                "saved": bool(r[9]),
                "origin": r[10],
            }
            for r in spark_rows
        ]
    finally:
        conn.close()

    payload = {
        "date": date_str,
        "focus_topics": focus_topics,
        "voice_scenes": voice_scenes,
        "ag_sessions": ag_sessions,
        "existing_day_ai": existing_day_ai,
        "recent_sparks": recent_sparks,
    }

    text = json.dumps(payload, ensure_ascii=False, indent=2)
    if args.out:
        out_dir = os.path.dirname(os.path.abspath(args.out))
        if out_dir:
            os.makedirs(out_dir, exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as f:
            f.write(text)
        print(
            f"Exported {date_str} -> {args.out} "
            f"(voice_scenes={len(voice_scenes)}, ag_sessions={len(ag_sessions)}, "
            f"day_ai={'yes' if existing_day_ai else 'no'}, recent_sparks={len(recent_sparks)}, "
            f"focus_topics={len(focus_topics)})"
        )
    else:
        print(text)


def _require_int(obj: dict, key: str, ctx: str) -> int:
    val = obj.get(key)
    if isinstance(val, bool) or not isinstance(val, int):
        raise ValueError(f"{ctx}.{key} must be int")
    return val


def _require_str(obj: dict, key: str, ctx: str, allow_none: bool = False):
    val = obj.get(key)
    if val is None and allow_none:
        return None
    if not isinstance(val, str):
        raise ValueError(f"{ctx}.{key} must be str" + (" or null" if allow_none else ""))
    return val


def _require_str_list(obj: dict, key: str, ctx: str):
    val = obj.get(key)
    if not isinstance(val, list) or not all(isinstance(x, str) for x in val):
        raise ValueError(f"{ctx}.{key} must be list[str]")
    return val


def validate_apply_payload(data: dict):
    if not isinstance(data, dict):
        raise ValueError("Top-level JSON must be an object")

    # scene_sums
    if "scene_sums" not in data or not isinstance(data["scene_sums"], list):
        raise ValueError("scene_sums is required and must be a list")
    scene_sums = []
    for idx, item in enumerate(data["scene_sums"]):
        ctx = f"scene_sums[{idx}]"
        if not isinstance(item, dict):
            raise ValueError(f"{ctx} must be an object")
        a_ms = _require_int(item, "a_ms", ctx)
        b_ms = _require_int(item, "b_ms", ctx)
        sig = _require_str(item, "sig", ctx)
        body = item.get("body")
        if not isinstance(body, dict):
            raise ValueError(f"{ctx}.body must be an object")
        bctx = f"{ctx}.body"
        clean_body = {
            "topic": _require_str(body, "topic", bctx, allow_none=True),
            "title": _require_str(body, "title", bctx),
            "tags": _require_str_list(body, "tags", bctx),
            "gist": _require_str(body, "gist", bctx),
            "points": _require_str_list(body, "points", bctx),
            "todos": _require_str_list(body, "todos", bctx),
        }
        scene_sums.append({"a_ms": a_ms, "b_ms": b_ms, "sig": sig, "body": clean_body})

    # optional day_ai
    day_ai = None
    if data.get("day_ai") is not None:
        d = data["day_ai"]
        if not isinstance(d, dict):
            raise ValueError("day_ai must be an object or null")
        day_ai = {
            "headline": _require_str(d, "headline", "day_ai"),
            "highlights": _require_str_list(d, "highlights", "day_ai"),
            "body": _require_str(d, "body", "day_ai", allow_none=True),
            "tip": _require_str(d, "tip", "day_ai", allow_none=True),
        }

    # optional sparks
    sparks = None
    if data.get("sparks") is not None:
        if not isinstance(data["sparks"], list):
            raise ValueError("sparks must be a list or null")
        sparks = []
        for idx, sp in enumerate(data["sparks"]):
            ctx = f"sparks[{idx}]"
            if not isinstance(sp, dict):
                raise ValueError(f"{ctx} must be an object")
            conf = sp.get("conf")
            if isinstance(conf, bool) or not isinstance(conf, (int, float)) or not (0.0 <= float(conf) <= 1.0):
                raise ValueError(f"{ctx}.conf must be a number in [0, 1]")
            sparks.append({
                "a_ms": _require_int(sp, "a_ms", ctx),
                "t_ms": _require_int(sp, "t_ms", ctx),
                "topic": _require_str(sp, "topic", ctx),
                "title": _require_str(sp, "title", ctx),
                "quote": _require_str(sp, "quote", ctx),
                "conf": round(float(conf), 2),
            })

    # optional insights
    insights = None
    if data.get("insights") is not None:
        if not isinstance(data["insights"], list):
            raise ValueError("insights must be a list or null")
        insights = []
        for idx, ins in enumerate(data["insights"]):
            ctx = f"insights[{idx}]"
            if not isinstance(ins, dict):
                raise ValueError(f"{ctx} must be an object")
            insights.append({
                "tag": _require_str(ins, "tag", ctx),
                "span": _require_str(ins, "span", ctx),
                "short": _require_str(ins, "short", ctx),
                "title": _require_str(ins, "title", ctx),
                "sub": _require_str(ins, "sub", ctx),
                "evidence": _require_str_list(ins, "evidence", ctx),
                "tip": _require_str(ins, "tip", ctx, allow_none=True),
            })

    return scene_sums, day_ai, sparks, insights


def cmd_apply(args):
    date_str = parse_date(args.date).isoformat()
    model = (args.model or "").strip()
    if not model.startswith("nightly:"):
        raise SystemExit(f"Invalid --model {model!r}: must start with 'nightly:'")

    try:
        with open(args.infile, encoding="utf-8") as f:
            raw = json.load(f)
    except (OSError, ValueError) as exc:
        raise SystemExit(f"Failed to read JSON {args.infile!r}: {exc}") from exc

    try:
        scene_sums, day_ai, sparks, insights = validate_apply_payload(raw)
    except ValueError as exc:
        raise SystemExit(f"Validation failed: {exc}") from exc

    now_s = int(time.time())
    now_ms = int(time.time() * 1000)

    if args.dry_run:
        conn = open_ro(args.db)
        try:
            existing_scene = {
                r[0] for r in conn.execute("select a_ms from scene_sum where day=?", (date_str,)).fetchall()
            }
            scene_update = sum(1 for x in scene_sums if x["a_ms"] in existing_scene)
            scene_insert = len(scene_sums) - scene_update
            sparks_delete = (
                conn.execute(
                    "select count(*) from sparks where day=? and origin='nightly' and saved=0 and coalesce(status,'') not in ('rescued','dismissed')",
                    (date_str,),
                ).fetchone()[0]
                if sparks is not None else 0
            )
            max_gen = conn.execute("select coalesce(max(gen), 0) from insights").fetchone()[0]
            next_gen = max(max_gen, now_s) + 1
        finally:
            conn.close()
        print(
            f"[DRY-RUN] date={date_str} model={model}\n"
            f"  scene_sum : {len(scene_sums)} total (insert={scene_insert}, replace={scene_update})\n"
            f"  day_ai    : {'upsert 1' if day_ai is not None else 'skip'}\n"
            f"  sparks    : {f'clear_old_nightly={sparks_delete}, insert={len(sparks)}' if sparks is not None else 'skip'}\n"
            f"  insights  : {f'insert={len(insights)} (gen={next_gen})' if insights is not None else 'skip'}"
        )
        return

    if not os.path.exists(args.db):
        raise SystemExit(f"Database not found: {args.db}")

    conn = sqlite3.connect(args.db, timeout=10, isolation_level=None)
    try:
        conn.execute("PRAGMA busy_timeout=5000")
        # Safe schema migration in case server has not restarted yet
        if "model" not in table_columns(conn, "day_ai"):
            conn.execute("ALTER TABLE day_ai ADD COLUMN model text")
        if "model" not in table_columns(conn, "insights"):
            conn.execute("ALTER TABLE insights ADD COLUMN model text")

        conn.execute("BEGIN IMMEDIATE")
        try:
            for item in scene_sums:
                conn.execute(
                    "insert or replace into scene_sum(day, a_ms, b_ms, sig, body, model, created_ms) values(?,?,?,?,?,?,?)",
                    (
                        date_str,
                        item["a_ms"],
                        item["b_ms"],
                        item["sig"],
                        json.dumps(item["body"], ensure_ascii=False),
                        model,
                        now_ms,
                    ),
                )

            if day_ai is not None:
                body_json = json.dumps(day_ai, ensure_ascii=False)
                dsig = hashlib.sha1(body_json.encode()).hexdigest()[:16]
                conn.execute(
                    "insert or replace into day_ai(day, sig, body, created_ms, model) values(?,?,?,?,?)",
                    (date_str, dsig, body_json, now_ms, model),
                )

            deleted_sparks = 0
            inserted_sparks = 0
            if sparks is not None:
                cur = conn.execute(
                    """delete from sparks
                       where day=?
                         and origin='nightly'
                         and saved=0
                         and coalesce(status, '') not in ('rescued', 'dismissed')""",
                    (date_str,),
                )
                deleted_sparks = cur.rowcount
                for sp in sparks:
                    status = "recent" if sp["conf"] >= SPARK_HI else "filtered"
                    conn.execute(
                        """insert into sparks(
                               created_ms, day, a_ms, t_ms, dur_ms, who, source, place,
                               topic, title, quote, conf, status, saved, origin, updated_ms
                           ) values(?,?,?,?,?,?,?,?,?,?,?,?,?,0,'nightly',?)""",
                        (
                            now_ms,
                            date_str,
                            sp["a_ms"],
                            sp["t_ms"],
                            None,
                            "me",
                            "nightly",
                            None,
                            sp["topic"][:12],
                            sp["title"][:40],
                            sp["quote"][:120],
                            sp["conf"],
                            status,
                            now_ms,
                        ),
                    )
                    inserted_sparks += 1

            next_gen = None
            inserted_insights = 0
            if insights is not None:
                existing_gen = conn.execute("select coalesce(max(gen), 0) from insights").fetchone()[0]
                next_gen = max(existing_gen, now_s) + 1
                isig = hashlib.sha1(json.dumps(insights, ensure_ascii=False).encode()).hexdigest()[:16]
                for ins in insights:
                    tag = ins["tag"] if ins["tag"] in ("规律", "汇聚", "跟进") else "规律"
                    conn.execute(
                        """insert into insights(
                               gen, created_ms, sig, tag, span, short, title, sub,
                               evidence, tip, card_id, done, model
                           ) values(?,?,?,?,?,?,?,?,?,?,null,0,?)""",
                        (
                            next_gen,
                            now_ms,
                            isig,
                            tag,
                            ins["span"][:24],
                            ins["short"][:40],
                            ins["title"][:80],
                            ins["sub"][:80],
                            json.dumps([x[:80] for x in ins["evidence"][:3]], ensure_ascii=False),
                            ins["tip"][:80] if ins["tip"] is not None else None,
                            model,
                        ),
                    )
                    inserted_insights += 1

            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
    finally:
        conn.close()

    print(
        f"Applied {date_str} (model={model}): "
        f"scene_sum={len(scene_sums)}, day_ai={1 if day_ai is not None else 0}, "
        f"sparks=-{deleted_sparks}/+{inserted_sparks}, "
        f"insights={inserted_insights}" + (f" (gen={next_gen})" if next_gen is not None else "")
    )


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Yuyin nightly slow-track distillation tool")
    p.add_argument("--db", default=DEFAULT_DB, help=f"Path to yuyin.db (default: {DEFAULT_DB})")
    sub = p.add_subparsers(dest="cmd", required=True)

    pe = sub.add_parser("export", help="Read-only export of daily distillation material")
    pe.add_argument("--date", required=True, help="Target date YYYY-MM-DD")
    pe.add_argument("--out", default=None, help="Optional output JSON file path")
    pe.add_argument("--db", default=argparse.SUPPRESS, help="Override path to yuyin.db")
    pe.set_defaults(func=cmd_export)

    pa = sub.add_parser("apply", help="Validate and atomically write nightly distillation results")
    pa.add_argument("--date", required=True, help="Target date YYYY-MM-DD")
    pa.add_argument("--in", dest="infile", required=True, help="Input JSON file path")
    pa.add_argument("--model", default="nightly:pro", help="Model tag (must start with 'nightly:')")
    pa.add_argument("--dry-run", action="store_true", help="Validate and print summary without writing DB")
    pa.add_argument("--db", default=argparse.SUPPRESS, help="Override path to yuyin.db")
    pa.set_defaults(func=cmd_apply)
    return p


def main():
    parser = build_parser()
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
