#!/usr/bin/env python3
"""zcode 任务透视 — 看 ZCode/GLM agent 在干什么（不用截图）

用法:
  python3 zcode-peek.py            # 最近会话概览
  python3 zcode-peek.py <session_id前缀>  # 指定会话
  python3 zcode-peek.py -f         # 只看最新会话的完整进度

数据源: ~/.zcode/cli/db/db.sqlite (只读查询, 不影响运行中的 agent)
"""
import sqlite3, json, sys, datetime, glob, os

DB = os.path.expanduser("~/.zcode/cli/db/db.sqlite")
con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
con.row_factory = sqlite3.Row
cur = con.cursor()

def ts(ms):
    try: return datetime.datetime.fromtimestamp(ms/1000).strftime("%H:%M:%S")
    except: return "?"

def find_session(prefix=None):
    if prefix:
        r = cur.execute("SELECT * FROM session WHERE id LIKE ? ORDER BY time_updated DESC LIMIT 1", (f"{prefix}%",)).fetchone()
        return r
    return cur.execute("SELECT * FROM session WHERE directory LIKE '%Battery-Health%' ORDER BY time_updated DESC LIMIT 1").fetchone() \
        or cur.execute("SELECT * FROM session ORDER BY time_updated DESC LIMIT 1").fetchone()

def show(s):
    print(f"== {s['id']} | {s['title']} | updated {ts(s['time_updated'])} ==")
    print("-- todos --")
    for r in cur.execute("SELECT content, status FROM todo WHERE session_id=? ORDER BY position", (s["id"],)):
        mark = {"pending":"⏳","in_progress":"▶️","completed":"✅","cancelled":"🚫"}.get(r["status"], r["status"])
        print(f"  {mark} {r['content'][:80]}")
    print("\n-- 最近 12 次工具调用 --")
    for r in cur.execute("SELECT tool_name,status,exit_code,duration_ms,started_at,error_message FROM tool_usage WHERE session_id=? ORDER BY started_at DESC LIMIT 12", (s["id"],)):
        err = f" ⚠️{str(r['error_message'])[:60]}" if r["error_message"] else ""
        print(f"  {ts(r['started_at'])} {r['tool_name'][:22]:22s} {r['status'][:9]:9s} exit={r['exit_code']} {r['duration_ms']}ms{err}")
    print("\n-- 最近 6 条消息（含思考）--")
    for m in reversed(cur.execute("SELECT * FROM message WHERE session_id=? ORDER BY time_created DESC LIMIT 6", (s["id"],)).fetchall()):
        try: md = json.loads(m["data"])
        except: md = {}
        role = md.get("role", "?")
        parts = cur.execute("SELECT data FROM part WHERE message_id=? ORDER BY sequence", (m["id"],)).fetchall()
        texts = []
        for p in parts:
            try: d = json.loads(p["data"])
            except: continue
            t = d.get("type")
            if t == "text": texts.append(d.get("text","")[:150])
            elif t == "tool-call": texts.append(f"[tool:{d.get('toolName','?')}]")
            elif t == "tool-result": texts.append(f"[结果:{d.get('status','?')}]")
            elif t == "reasoning": texts.append(f"[💭{d.get('text','')[:100]}]")
        print(f"  [{ts(m['time_created'])}] {role[:8]:8s} {' '.join(texts)[:260]}")

if __name__ == "__main__":
    prefix = None
    if len(sys.argv) > 1 and sys.argv[1] != "-f":
        prefix = sys.argv[1]
    s = find_session(prefix)
    if s: show(s)
    else: print("没有找到会话")
    con.close()
