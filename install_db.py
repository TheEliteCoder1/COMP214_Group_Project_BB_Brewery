"""Create the Brewbean's procedures/functions using the SAME connection as Flask.

    python install_db.py          # create/replace the 12 objects, then check them
    python install_db.py --demo   # also add the demo data (sale items, basket 16)

Skips the SQL*Plus-only lines (SET, EXECUTE, VARIABLE, PRINT, COLUMN) and tests
in sql/bb_brewery.sql; it runs only the CREATE OR REPLACE blocks."""
import re
import sys
from pathlib import Path

import oracledb

import db

SQL_FILE = Path(__file__).parent / "sql" / "bb_brewery.sql"
BLOCK = re.compile(
    r"^\s*(CREATE OR REPLACE (?:PROCEDURE|FUNCTION)\s+\w+.*?)^/\s*$",
    re.I | re.S | re.M)


def main():
    text = SQL_FILE.read_text(encoding="utf-8")
    blocks = BLOCK.findall(text)
    print(f"Found {len(blocks)} procedures/functions in {SQL_FILE.name}")

    with db.connection() as conn:
        cur = conn.cursor()
        cur.execute("SELECT USER FROM dual")
        print("Connected as:", cur.fetchone()[0])

        for b in blocks:
            name = re.search(r"(?:PROCEDURE|FUNCTION)\s+(\w+)", b, re.I).group(1)
            try:
                cur.execute(b.strip())
                print(f"  created  {name}")
            except oracledb.DatabaseError as e:
                print(f"  FAILED   {name}: {e}")

        cur.execute("""SELECT object_name, status FROM user_objects
                        WHERE object_type IN ('PROCEDURE','FUNCTION')
                          AND object_name IN ('PROD_NAME_SP','PROD_ADD_SP','PROD_SEARCH_SP',
                              'TAX_CALC_SF','TAX_COST_SP','STATUS_SHIP_SP','MEMBER_CK_SP',
                              'BASKET_ADD_SP','CK_SALE_SF','BASKET_STOCK_SP','TOT_PURCH_SF',
                              'SHOPPER_SPEND_SP')
                        ORDER BY object_name""")
        rows = cur.fetchall()
        print(f"\n{len(rows)} of 12 objects present:")
        for n, s in rows:
            print(f"  {s:8} {n}")
        cur.execute("SELECT name, line, text FROM user_errors ORDER BY name, sequence")
        for n, line, t in cur.fetchall():
            print(f"  ERROR {n} line {line}: {t}")

        if "--demo" in sys.argv:
            cur.execute("""UPDATE bb_product SET salestart = TRUNC(SYSDATE),
                              saleend = TRUNC(SYSDATE) + 30, saleprice = ROUND(price * 0.9, 2)
                            WHERE idproduct IN (8, 9)""")
            cur.callproc("basket_add_sp", [10, 16, 10.00, 60, 2, 4])
            conn.commit()
            print("\nDemo data added (sale on products 8 and 9; basket 16 out of stock).")


if __name__ == "__main__":
    main()
