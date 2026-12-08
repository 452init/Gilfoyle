# brain.py
import os
import sqlite3
import ast
import operator
import json
import re
import subprocess
from datetime import datetime
import hashlib

# === DB INIT ===
def init_db():
    con = sqlite3.connect("brain.db")
    cur = con.cursor()
    cur.execute("""
    CREATE VIRTUAL TABLE IF NOT EXISTS docs USING fts5(
        title,
        url UNINDEXED,
        fetched_at UNINDEXED,
        body,
        content_hash UNINDEXED,
        tokenize='porter'
    )
    """)
    cur.execute("""
    CREATE TABLE IF NOT EXISTS memory (
        id INTEGER PRIMARY KEY,
        kind TEXT,
        content TEXT,
        source_turn TEXT,
        confidence REAL DEFAULT 0.6,
        created_at TEXT,
        last_confirmed TEXT,
        expires_at TEXT,
        superseded_by INTEGER
    )
    """)
    con.commit()
    return con

# === CALC ===
OPS = {ast.Add: operator.add, ast.Sub: operator.sub,
       ast.Mult: operator.mul, ast.Div: operator.truediv, ast.Mod: operator.mod}

def calc(expr):
    try:
        node = ast.parse(expr.strip(), mode='eval').body
        def _eval(node):
            if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
                return node.value
            elif isinstance(node, ast.BinOp) and type(node.op) in OPS:
                return OPS[type(node.op)](_eval(node.left), _eval(node.right))
            raise ValueError
        return _eval(node)
    except:
        return "Error: Only basic math allowed"

# === INGEST FILE INTO DB ===
def ingest_file(file_path):
    con = sqlite3.connect("brain.db")
    cur = con.cursor()
    abs_path = os.path.abspath(file_path)
    with open(file_path, 'r', encoding='utf-8', errors='ignore') as f:
        text = f.read()

    if len(text) < 10:
        return

    chunks = [text[i:i+1000] for i in range(0, len(text), 800)]
    content_hash = hashlib.sha256(text.encode()).hexdigest()

    for i, chunk in enumerate(chunks):
        title = f"{os.path.basename(file_path)} - chunk {i}"
        cur.execute("""
            INSERT OR IGNORE INTO docs (title, url, fetched_at, body, content_hash)
            VALUES (?, ?, ?, ?, ?)
        """, (title, f"file://{abs_path}", datetime.utcnow().isoformat(), chunk, content_hash))
    con.commit()
    print(f"[S{cur.lastrowid - len(chunks) + 1}] Ingested {len(chunks)} chunks")

# === RETRIEVE FROM DB ===
def retrieve(query, k=4):
    con = sqlite3.connect("brain.db")
    cur = con.cursor()
    try:
        rows = cur.execute("""
            SELECT rowid, title, body, snippet(docs, 3, '[', ']', '…', 12)
            FROM docs WHERE docs MATCH ? ORDER BY bm25(docs) LIMIT ?
        """, (query, k)).fetchall()
        return [{"id": r[0], "title": r[1], "body": r[2], "snippet": r[3]} for r in rows]
    except:
        return []

# === MEMORY ===
def remember(kind, content):
    con = sqlite3.connect("brain.db")
    con.execute("""
        INSERT INTO memory (kind, content, created_at, last_confirmed)
        VALUES (?, ?, datetime('now'), datetime('now'))
    """, (kind, content))
    con.commit()
    print(f"🧠 Stored: {kind}")

def forget(mid):
    con = sqlite3.connect("brain.db")
    con.execute("UPDATE memory SET expires_at = datetime('now') WHERE id = ?", (mid,))
    con.commit()
    print(f"🗑️ Memory {mid} expired")

def retrieve_memory(query, k=3):
    con = sqlite3.connect("brain.db")
    cur = con.cursor()
    rows = cur.execute("""
        SELECT content FROM memory
        WHERE expires_at IS NULL
        ORDER BY created_at DESC LIMIT ?
    """, (k,)).fetchall()
    return [r[0] for r in rows]

# === VERIFY CITATIONS ===
def verify_citations(answer, available_ids):
    cited = set(re.findall(r"\[S(\d+)\]", answer))
    available = set(str(i) for i in available_ids)
    return cited.issubset(available)

# === LOG TURN ===
def log_turn(prompt, answer, evidence_ids, confidence):
    with open("turns.jsonl", "a") as f:
        f.write(json.dumps({
            "ts": datetime.utcnow().isoformat(),
            "prompt": prompt,
            "answer": answer,
            "evidence_ids": evidence_ids,
            "confidence": confidence,
            "verified": None,
            "correct": None
        }) + "\n")

# === PARSE CONFIDENCE ===
def parse_confidence(text):
    match = re.search(r"Confidence:\s*([0-1]\.\d+)", text)
    return float(match.group(1)) if match else 0.5
