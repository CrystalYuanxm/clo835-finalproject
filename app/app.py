# Small web app for CLO835 Project 6: shows the student ID and the row count of `records`.
import os
import time
import pymysql
from flask import Flask

app = Flask(__name__)

# Same env var names as the course's assignment-1 app
DBHOST = os.environ.get("DBHOST", "localhost")
DBPORT = int(os.environ.get("DBPORT", "3306"))
DBUSER = os.environ.get("DBUSER", "app")
DBPWD = os.environ.get("DBPWD", "")
DATABASE = os.environ.get("DATABASE", "migrate")
STUDENT_ID = os.environ.get("STUDENT_ID", "unknown")


def get_conn():
    # New connection per request: survives DB restarts and the cutover
    return pymysql.connect(host=DBHOST, port=DBPORT, user=DBUSER,
                           password=DBPWD, database=DATABASE,
                           connect_timeout=3, autocommit=True)


@app.route("/")
def home():
    # Page required by the project: student ID + row count
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT COUNT(*) FROM records")
            count = cur.fetchone()[0]
    finally:
        conn.close()
    return f"<h1>CLO835 Project 6 - {STUDENT_ID}</h1><p>records: {count}</p>\n"


@app.route("/add", methods=["POST"])
def add():
    # Insert one row; payload embeds the student ID
    payload = f"app-{STUDENT_ID}-{int(time.time())}"
    conn = get_conn()
    try:
        with conn.cursor() as cur:
            cur.execute("INSERT INTO records (payload) VALUES (%s)", (payload,))
    finally:
        conn.close()
    return f"inserted {payload}\n"


@app.route("/healthz")
def healthz():
    # Readiness check: DB reachable and login works (no table needed, so cluster b is ready before restore)
    try:
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
        finally:
            conn.close()
        return "ok"
    except Exception:
        return "db down", 503


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)

