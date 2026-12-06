import os
from datetime import date
from functools import wraps

import oracledb
from flask import (Flask, flash, redirect, render_template, request,
                   session, url_for)

import db

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET_KEY", "dev-only-change-me")


# ---------- helpers ----------
def login_required(view):
    @wraps(view)
    def wrapper(*a, **kw):
        if "user" not in session:
            return redirect(url_for("login", next=request.path))
        return view(*a, **kw)
    return wrapper




def products_dropdown():
    return db.query("SELECT idproduct, productname FROM bb_product ORDER BY productname")[1]


# ---------- login ----------
@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        try:
            name, cookie, check = db.call_proc_out(
                "member_ck_sp",
                [request.form["username"], request.form["password"]],
                [str, str, str])
        except oracledb.DatabaseError as e:
            flash(db.clean_error(e), "error")
            return render_template("login.html")
        if check == "VALID":
            session["user"] = name
            flash(f"Welcome, {name}", "ok")
            return redirect(request.args.get("next") or url_for("home"))
        flash("Invalid username or password", "error")
    return render_template("login.html")

# ---------- register ----------
@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        f = request.form
        if f["password"] != f["confirm"]:
            flash("Passwords do not match", "error")
            return render_template("register.html", form=f)
        limits = {"firstname": 15, "lastname": 20, "email": 25, "username": 8, "password": 8}
        too_long = [k for k, n in limits.items() if len(f[k].strip()) > n]
        if too_long:
            flash("Too long: " + ", ".join(too_long), "error")
            return render_template("register.html", form=f)
        if len(f["password"]) < 4:
            flash("Password must be 4 to 8 characters", "error")
            return render_template("register.html", form=f)
        try:
            db.call_proc("shopper_add_sp", [
                f["firstname"].strip(), f["lastname"].strip(),
                f["email"].strip(), f["username"].strip(), f["password"]])
        except oracledb.DatabaseError as e:
            flash(db.clean_error(e), "error")
            return render_template("register.html", form=f)
        flash("Account created. Please log in.", "ok")
        return redirect(url_for("login"))
    return render_template("register.html", form={})


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.route("/")
@login_required
def home():
    return render_template("home.html")


# ---------- Task 1: change product description ----------
@app.route("/product/description", methods=["GET", "POST"])
@login_required
def change_description():
    if request.method == "POST":
        try:
            db.call_proc("prod_name_sp",
                         [int(request.form["idproduct"]), request.form["description"]])
            flash("Description updated", "ok")
        except oracledb.DatabaseError as e:
            flash(db.clean_error(e), "error")
        return redirect(url_for("change_description"))
    return render_template("change_description.html", products=products_dropdown())


# ---------- Task 2: add product, list, search ----------
@app.route("/product/add", methods=["GET", "POST"])
@login_required
def add_product():
    if request.method == "POST":
        f = request.form
        try:
            db.call_proc("prod_add_sp", [
                f["name"], f["description"], f["image"],
                float(f["price"]), 1 if f.get("active") else 0])
            flash("Product added", "ok")
        except (oracledb.DatabaseError, ValueError) as e:
            flash(db.clean_error(e) if isinstance(e, oracledb.DatabaseError) else "Price must be a number", "error")
        return redirect(url_for("add_product"))
    cols, rows = db.query(
        "SELECT idproduct, productname, description, productimage, price, active "
        "FROM bb_product ORDER BY idproduct")
    return render_template("add_product.html", cols=cols, rows=rows)


@app.route("/product/search")
@login_required
def search_product():
    term = request.args.get("name", "")
    cols, rows = ([], [])
    if term:
        cols, rows = db.call_proc_cursor("prod_search_sp", [term])
    return render_template("search_product.html", term=term, cols=cols, rows=rows)


# ---------- Task 3: tax ----------
@app.route("/tax", methods=["GET", "POST"])
@login_required
def tax():
    tax_amt = None
    states = db.query("SELECT state, taxrate FROM bb_tax ORDER BY state")[1]
    if request.method == "POST":
        try:
            (tax_amt,) = db.call_proc_out(
                "tax_cost_sp",
                [request.form["state"], float(request.form["subtotal"])], [float])
        except (oracledb.DatabaseError, ValueError):
            flash("Enter a valid state and numeric subtotal", "error")
    return render_template("tax.html", states=states, tax_amt=tax_amt)


# ---------- Task 4: ship order ----------
@app.route("/order/ship", methods=["GET", "POST"])
@login_required
def ship_order():
    if request.method == "POST":
        f = request.form
        try:
            db.call_proc("status_ship_sp", [
                int(f["basketid"]),
                date.fromisoformat(f["shipdate"]),   # a date object, not a string
                f["shipper"], f["shipnum"]])
            flash("Shipping status added", "ok")
        except (oracledb.DatabaseError, ValueError) as e:
            flash(db.clean_error(e) if isinstance(e, oracledb.DatabaseError) else "Check basket ID and date", "error")
        return redirect(url_for("ship_order"))
    return render_template("ship_order.html")


# ---------- Task 5: add to basket ----------
@app.route("/basket/add", methods=["GET", "POST"])
@login_required
def basket_add():
    if request.method == "POST":
        f = request.form
        bid = f.get("idbasket")
        try:
            qty = int(f["quantity"])
            if not 1 <= qty <= 99:          # QUANTITY is NUMBER(2)
                raise ValueError
            db.call_proc("basket_add_sp", [
                int(f["idproduct"]), int(bid), float(f["price"]),
                qty, int(f["size"]), int(f["form"])])
            flash("Item added to basket", "ok")
        except oracledb.DatabaseError as e:
            flash(db.clean_error(e), "error")
        except ValueError:
            flash("Quantity must be a whole number from 1 to 99", "error")
        return redirect(url_for("basket_add", basket=bid))

    baskets = db.query("SELECT idbasket FROM bb_basket ORDER BY idbasket")[1]
    selected = request.args.get("basket", type=int)
    cols, rows = [], []
    if selected is not None:
        cols, rows = db.query("""
            SELECT bi.idbasketitem, p.productname, bi.price, bi.quantity,
                   bi.option1 AS item_size, bi.option2 AS item_form
              FROM bb_basketitem bi
              JOIN bb_product p ON p.idproduct = bi.idproduct
             WHERE bi.idbasket = :b
             ORDER BY bi.idbasketitem""", b=selected)
    return render_template("basket_add.html", products=products_dropdown(),
                           baskets=baskets, selected=selected, cols=cols, rows=rows)


# ---------- Task 6: sale products ----------
@app.route("/products")
@login_required
def product_page():
    cols, rows = db.query("""
        SELECT idproduct, productname, price,
               CAST(ck_sale_sf(SYSDATE, idproduct) AS VARCHAR2(12)) AS sale_msg,
               CASE WHEN ck_sale_sf(SYSDATE, idproduct) = 'ON SALE!'
                    THEN saleprice ELSE price END AS current_price
          FROM bb_product ORDER BY productname""")
    return render_template("products.html", cols=cols, rows=rows)


# ---------- Report 1: stock check ----------
@app.route("/reports/stock", methods=["GET", "POST"])
@login_required
def report_stock():
    baskets = db.query("SELECT DISTINCT idbasket FROM bb_basketitem ORDER BY idbasket")[1]
    msg, detail = None, None
    if request.method == "POST":
        bid = int(request.form["idbasket"])
        (msg,) = db.call_proc_out("basket_stock_sp", [bid], [str])
        detail = db.query("""
            SELECT p.productname, bi.quantity, p.stock,
                   CASE WHEN p.stock >= bi.quantity THEN 'In stock' ELSE 'Short' END AS status
              FROM bb_basketitem bi JOIN bb_product p ON p.idproduct = bi.idproduct
             WHERE bi.idbasket = :b""", b=bid)
    return render_template("report_stock.html", baskets=baskets, msg=msg, detail=detail)


# ---------- Report 2: shopper spending ----------
@app.route("/reports/spending", methods=["GET", "POST"])
@login_required
def report_spending():
    shoppers = db.query("SELECT idshopper FROM bb_shopper ORDER BY idshopper")[1]
    cols, rows = [], []
    if request.method == "POST":
        try:   # empty value = all shoppers; validation lives in the DB
            cols, rows = db.call_proc_cursor("shopper_spend_sp", [request.form.get("idshopper", "")])
        except oracledb.DatabaseError as e:
            flash(db.clean_error(e), "error")
    return render_template("report_spending.html", shoppers=shoppers, cols=cols, rows=rows)


if __name__ == "__main__":
    app.run(debug=True)
