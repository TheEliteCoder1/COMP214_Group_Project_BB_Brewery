"""Oracle connection pool + helpers. All SQL logic lives in the database;
Flask only calls the stored procedures/functions from sql/bb_brewery.sql."""
import os
from contextlib import contextmanager

import oracledb
from dotenv import load_dotenv

load_dotenv()

_pool = None


def get_pool():
    global _pool
    if _pool is None:
        # python-oracledb "thin" mode: no Oracle Client install needed
        _pool = oracledb.create_pool(
            user=os.environ["ORACLE_USER"],
            password=os.environ["ORACLE_PASSWORD"],
            dsn=os.environ["ORACLE_DSN"],
            min=1, max=4, increment=1,
        )
    return _pool


@contextmanager
def connection():
    conn = get_pool().acquire()
    try:
        yield conn
    finally:
        conn.close()  # returns it to the pool


def query(sql, **binds):
    """Run a SELECT; return (column_names, rows)."""
    with connection() as conn:
        cur = conn.cursor()
        cur.execute(sql, binds)
        cols = [d[0].lower() for d in cur.description]
        return cols, cur.fetchall()


def call_proc(name, args=()):
    """Call a procedure with only IN parameters (procedure commits itself)."""
    with connection() as conn:
        conn.cursor().callproc(name, list(args))


def call_proc_cursor(name, args=()):
    """Call a procedure whose LAST parameter is an OUT SYS_REFCURSOR."""
    with connection() as conn:
        ref = conn.cursor()
        conn.cursor().callproc(name, [*args, ref])
        cols = [d[0].lower() for d in ref.description]
        return cols, ref.fetchall()


def call_proc_out(name, args, out_types):
    """Call a procedure whose trailing params are OUT scalars.
    out_types: e.g. [float] or [str, str, str]. Returns the OUT values."""
    with connection() as conn:
        cur = conn.cursor()
        outs = [cur.var(t) for t in out_types]
        cur.callproc(name, [*args, *outs])
        return [o.getvalue() for o in outs]


def call_func(name, return_type, args=()):
    with connection() as conn:
        return conn.cursor().callfunc(name, return_type, list(args))


def clean_error(exc):
    msg = str(exc.args[0].message) if exc.args and hasattr(exc.args[0], "message") else str(exc)
    if "ORA-02291" in msg:
        return "That basket or product doesn't exist."
    first = msg.splitlines()[0]
    if first.startswith("ORA-2") and ": " in first:   # ORA-20xxx user errors
        return first.split(": ", 1)[1]
    return msg   # show everything for compile/other errors
