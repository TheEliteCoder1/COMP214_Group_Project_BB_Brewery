-- =====================================================================
-- Brewbean's back-end: procedures and queries for the web front end
-- Run in SQL Developer as a script (F5). Each block ends with "/".
-- =====================================================================
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- TASK 1: Change product description
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE prod_name_sp
  (p_prodid  IN bb_product.idproduct%TYPE,
   p_descrip IN bb_product.description%TYPE)
IS
BEGIN
  UPDATE bb_product
     SET description = p_descrip
   WHERE idproduct = p_prodid;

  IF SQL%ROWCOUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20001, 'Product ID ' || p_prodid || ' not found');
  END IF;

  COMMIT;
END prod_name_sp;
/

-- Drop-down list: show the name, send the ID to the procedure
SELECT idproduct, productname
  FROM bb_product
 ORDER BY productname;

-- Test
SELECT idproduct, description FROM bb_product WHERE idproduct = 1;
EXECUTE prod_name_sp(1, 'CapressoBar Model #388');
SELECT idproduct, description FROM bb_product WHERE idproduct = 1;

-- ---------------------------------------------------------------------
-- TASK 2: Add a product, list products, search by name
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE prod_add_sp
  (p_name    IN bb_product.productname%TYPE,
   p_descrip IN bb_product.description%TYPE,
   p_image   IN bb_product.productimage%TYPE,
   p_price   IN bb_product.price%TYPE,
   p_active  IN bb_product.active%TYPE)
IS
BEGIN
  INSERT INTO bb_product
    (idproduct, productname, description, productimage, price, active)
  VALUES
    (bb_prodid_seq.NEXTVAL, p_name, p_descrip, p_image, p_price, p_active);

  COMMIT;
END prod_add_sp;
/

-- Search: returns matching rows as a cursor the front end can loop over
CREATE OR REPLACE PROCEDURE prod_search_sp
  (p_name    IN  bb_product.productname%TYPE,
   p_results OUT SYS_REFCURSOR)
IS
BEGIN
  OPEN p_results FOR
    SELECT idproduct, productname, description, productimage, price, active
      FROM bb_product
     WHERE UPPER(productname) LIKE '%' || UPPER(TRIM(p_name)) || '%'
     ORDER BY productname;
END prod_search_sp;
/

-- Full product list (shown under the form after an insert)
SELECT idproduct, productname, description, productimage, price, active
  FROM bb_product
 ORDER BY idproduct;

-- Test
EXECUTE prod_add_sp('Roasted Blend', 'Well-balanced mix of roasted beans, a medium body', 'roasted.jpg', 9.50, 1);
SELECT * FROM bb_product WHERE productname = 'Roasted Blend';

VARIABLE rc REFCURSOR
EXECUTE prod_search_sp('roast', :rc);
PRINT rc



-- ---------------------------------------------------------------------
-- TASK 3: Calculating the Tax on an Order
-- ---------------------------------------------------------------------
-- Function does the calculation (reusable, can be used inside SELECT)
CREATE OR REPLACE FUNCTION tax_calc_sf
  (p_state    IN bb_tax.state%TYPE,
   p_subtotal IN NUMBER)
  RETURN NUMBER
IS
  lv_tax NUMBER;
BEGIN
  SELECT ROUND(p_subtotal * taxrate, 2)
    INTO lv_tax
    FROM bb_tax
   WHERE state = UPPER(TRIM(p_state));
  RETURN lv_tax;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 0;            -- state not in BB_TAX: no tax
END tax_calc_sf;
/

CREATE OR REPLACE PROCEDURE tax_cost_sp
  (p_state    IN  bb_tax.state%TYPE,
   p_subtotal IN  NUMBER,
   p_tax      OUT NUMBER)
IS
BEGIN
  p_tax := tax_calc_sf(p_state, p_subtotal);
END tax_cost_sp;
/

-- Function test
SELECT tax_calc_sf('VA', 100) AS va_tax, tax_calc_sf('NY', 100) AS ny_tax FROM dual;

-- Drop-down list of states (optional)
SELECT state, taxrate FROM bb_tax ORDER BY state;

-- Test: expect $4.50
DECLARE
  lv_tax NUMBER;
BEGIN
  tax_cost_sp('VA', 100, lv_tax);
  DBMS_OUTPUT.PUT_LINE('Tax amount: ' || TO_CHAR(lv_tax, '$999.99'));
END;
/

-- ---------------------------------------------------------------------
-- TASK 4: Add shipping status to an order - Updating Order Status
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE status_ship_sp
  (p_basketid IN bb_basketstatus.idbasket%TYPE,
   p_date     IN bb_basketstatus.dtstage%TYPE,
   p_shipper  IN bb_basketstatus.shipper%TYPE,
   p_shipnum  IN bb_basketstatus.shippingnum%TYPE)
IS
BEGIN
  INSERT INTO bb_basketstatus
    (idstatus, idbasket, idstage, dtstage, shipper, shippingnum)
  VALUES
    (bb_status_seq.NEXTVAL, p_basketid, 3, p_date, p_shipper, p_shipnum);  -- 3 = shipped

  COMMIT;
END status_ship_sp;
/

-- Test
EXECUTE status_ship_sp(3, TO_DATE('20-FEB-2012', 'DD-MON-YYYY'), 'UPS', 'ZW2384YXK4957');
SELECT * FROM bb_basketstatus WHERE idbasket = 3;

-- ---------------------------------------------------------------------
-- LOGIN (marking guide asks for a login page)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE member_ck_sp
  (p_user   IN  bb_shopper.username%TYPE,
   p_pass   IN  bb_shopper.password%TYPE,
   p_name   OUT VARCHAR2,
   p_cookie OUT bb_shopper.cookie%TYPE,
   p_check  OUT VARCHAR2)
IS
BEGIN
  SELECT firstname || ' ' || lastname, cookie
    INTO p_name, p_cookie
    FROM bb_shopper
   WHERE username = p_user
     AND password = p_pass;
  p_check := 'VALID';
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    p_check := 'INVALID';
END member_ck_sp;
/

-- Test
SET SERVEROUTPUT ON
DECLARE
  lv_name   VARCHAR2(50);
  lv_cookie bb_shopper.cookie%TYPE;
  lv_check  VARCHAR2(10);
BEGIN
  member_ck_sp('rat55', 'kile', lv_name, lv_cookie, lv_check);
  DBMS_OUTPUT.PUT_LINE(lv_check || ' ' || lv_name || ' ' || lv_cookie);
  member_ck_sp('rat55', 'wrong', lv_name, lv_cookie, lv_check);
  DBMS_OUTPUT.PUT_LINE(lv_check);
END;
/
-- Helper only (not part of the app): lists valid logins for testing and the demo.
--SELECT idshopper, firstname, lastname, username, password FROM bb_shopper ORDER BY idshopper;
-- ---------------------------------------------------------------------
-- TASK 5: Add an item to a basket
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE basket_add_sp
  (p_prodid   IN bb_basketitem.idproduct%TYPE,
   p_basketid IN bb_basketitem.idbasket%TYPE,
   p_price    IN bb_basketitem.price%TYPE,
   p_qty      IN bb_basketitem.quantity%TYPE,
   p_size     IN bb_basketitem.option1%TYPE,    -- 1 or 2
   p_form     IN bb_basketitem.option2%TYPE)    -- 3 or 4
IS
BEGIN
  IF p_size NOT IN (1, 2) OR p_form NOT IN (3, 4) THEN
    RAISE_APPLICATION_ERROR(-20010, 'Size must be 1 or 2, form must be 3 or 4');
  END IF;

  INSERT INTO bb_basketitem
    (idbasketitem, idproduct, price, quantity, idbasket, option1, option2)
  VALUES
    (bb_idbasketitem_seq.NEXTVAL, p_prodid, p_price, p_qty, p_basketid, p_size, p_form);

  COMMIT;
END basket_add_sp;
/

-- Test: product 8, basket 14, price 10.80, qty 1, size 2, form 4
EXECUTE basket_add_sp(8, 14, 10.80, 1, 2, 4);
SELECT * FROM bb_basketitem WHERE idbasket = 14;


-- ---------------------------------------------------------------------
-- TASK 6: Identifying Sale Products
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ck_sale_sf
  (p_date   IN DATE,
   p_prodid IN bb_product.idproduct%TYPE)
  RETURN VARCHAR2
IS
  lv_start bb_product.salestart%TYPE;
  lv_end   bb_product.saleend%TYPE;
BEGIN
  SELECT salestart, saleend
    INTO lv_start, lv_end
    FROM bb_product
   WHERE idproduct = p_prodid;

  IF p_date BETWEEN lv_start AND lv_end THEN   -- NULL sale dates fall to ELSE
    RETURN 'ON SALE!';
  ELSE
    RETURN 'Great Deal!';
  END IF;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 'Product not found';
END ck_sale_sf;
/
-- ---------------------------------------------------------------------
-- Display formatting for SQL Developer script output (F5).
-- A function returning VARCHAR2 otherwise shows as a 4000-character-wide column.
-- ---------------------------------------------------------------------
COLUMN jun10    FORMAT A12
COLUMN jun19    FORMAT A12
COLUMN sale_msg FORMAT A12
-- ---------------------------------------------------------------------
-- Test required by the assignment: product 6 with two dates.
-- Product 6 (Guatamala) was on sale 01-JUN-2012 to 15-JUN-2012 in the
-- original data, so expect:
--   10-JUN-2012 -> ON SALE!   --   19-JUN-2012 -> Great Deal!
-- ---------------------------------------------------------------------
SELECT idproduct, salestart, saleend FROM bb_product WHERE idproduct = 6;

SELECT ck_sale_sf(TO_DATE('10-JUN-2012','DD-MON-YYYY'), 6) AS jun10,
       ck_sale_sf(TO_DATE('19-JUN-2012','DD-MON-YYYY'), 6) AS jun19
  FROM dual;
-- ---------------------------------------------------------------------
-- DEMO DATA FOR THE UI
-- The only sale in the original data ended in 2012, so with today's date
-- every product would show 'Great Deal!'. To demonstrate 'ON SALE!' on the
-- product page, we put two products on sale for 30 days starting today,
-- at 10% off:
--   Product 8 = Brazil
--   Product 9 = Ethiopia
-- Use these two products when presenting or testing the UI.
-- If the demo happens more than 30 days after running this, run it again.
-- ---------------------------------------------------------------------
UPDATE bb_product
   SET salestart = TRUNC(SYSDATE),
       saleend   = TRUNC(SYSDATE) + 30,
       saleprice = ROUND(price * 0.9, 2)
 WHERE idproduct IN (8, 9);
COMMIT;

-- Check the demo data
SELECT idproduct, productname, price, saleprice, salestart, saleend
  FROM bb_product
 WHERE idproduct IN (8, 9);

-- ---------------------------------------------------------------------
-- Query for the GUI product page (Flask runs this as is).
-- Uses today's date (SYSDATE), so the sale label is always current.
--   sale_msg      : 'ON SALE!' or 'Great Deal!' from CK_SALE_SF
--                   (CAST keeps the column short for display)
--   current_price : the sale price when on sale, otherwise the normal price
-- Expected: Brazil and Ethiopia show ON SALE! at the discounted price;
-- every other product shows Great Deal! at the normal price.
-- ---------------------------------------------------------------------
SELECT idproduct,
       productname,
       price,
       CAST(ck_sale_sf(SYSDATE, idproduct) AS VARCHAR2(12)) AS sale_msg,
       CASE WHEN ck_sale_sf(SYSDATE, idproduct) = 'ON SALE!'
            THEN saleprice ELSE price END                    AS current_price
  FROM bb_product
 ORDER BY productname;

-- =====================================================================
-- REPORTS
-- =====================================================================

-- ---------------------------------------------------------------------
-- REPORT 1: Are all items in a basket in stock? (explicit cursor)
-- Message comes back in an OUT parameter, because DBMS_OUTPUT
-- is not visible to a Python/Flask front end.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE basket_stock_sp
  (p_basketid IN  bb_basketitem.idbasket%TYPE,
   p_msg      OUT VARCHAR2)
IS
  CURSOR cur_basket (cp_basket bb_basketitem.idbasket%TYPE) IS
    SELECT bi.idbasket, bi.quantity, p.stock
      FROM bb_basketitem bi
      JOIN bb_product p ON p.idproduct = bi.idproduct
     WHERE bi.idbasket = cp_basket;

  rec_basket  cur_basket%ROWTYPE;
  lv_flag_txt CHAR(1) := 'Y';
  lv_count    NUMBER  := 0;
BEGIN
  OPEN cur_basket(p_basketid);
  LOOP
    FETCH cur_basket INTO rec_basket;
    EXIT WHEN cur_basket%NOTFOUND;
    lv_count := lv_count + 1;
    IF rec_basket.stock < rec_basket.quantity THEN
      lv_flag_txt := 'N';
    END IF;
  END LOOP;
  CLOSE cur_basket;

  IF lv_count = 0 THEN
    p_msg := 'Basket ' || p_basketid || ' has no items';
  ELSIF lv_flag_txt = 'Y' THEN
    p_msg := 'All items in stock!';
  ELSE
    p_msg := 'All items NOT in stock!';
  END IF;
END basket_stock_sp;
/

-- Drop-down list of baskets
SELECT DISTINCT idbasket FROM bb_basketitem ORDER BY idbasket;

-- Optional detail table under the message
SELECT p.productname, bi.quantity, p.stock,
       CASE WHEN p.stock >= bi.quantity THEN 'In stock' ELSE 'Short' END AS status
  FROM bb_basketitem bi
  JOIN bb_product p ON p.idproduct = bi.idproduct
 WHERE bi.idbasket = 6;

-- Test
DECLARE
  lv_msg VARCHAR2(100);
BEGIN
  basket_stock_sp(6, lv_msg);
  DBMS_OUTPUT.PUT_LINE('Basket 6: ' || lv_msg);
  basket_stock_sp(3, lv_msg);
  DBMS_OUTPUT.PUT_LINE('Basket 3: ' || lv_msg);
END;
/
-- ---------------------------------------------------------------------
-- DEMO DATA FOR REPORT 1
-- In the original data every basket item is in stock, so the report
-- would always say 'All items in stock!'. To demonstrate the
-- 'All items NOT in stock!' message, we add an item to basket 16 with a
-- quantity larger than the product's stock, using our own BASKET_ADD_SP
-- procedure from Task 5:
--   Product 10 = Espresso (stock 50), quantity 60, price 10.00,
--   size 2, form 4
-- Use basket 16 when presenting or testing the out-of-stock case in the UI.
-- Use basket 6 for the all-in-stock case.
-- ---------------------------------------------------------------------
EXECUTE basket_add_sp(10, 16, 10.00, 60, 2, 4);

-- Check the demo data: basket 16 should now have an item marked 'Short'
SELECT p.productname, bi.quantity, p.stock,
       CASE WHEN p.stock >= bi.quantity THEN 'In stock' ELSE 'Short' END AS status
  FROM bb_basketitem bi
  JOIN bb_product p ON p.idproduct = bi.idproduct
 WHERE bi.idbasket = 16;

-- ---------------------------------------------------------------------
-- Test both cases
--   Basket 6  -> All items in stock!
--   Basket 16 -> All items NOT in stock!
-- ---------------------------------------------------------------------
SET SERVEROUTPUT ON

DECLARE
  lv_msg VARCHAR2(100);
BEGIN
  basket_stock_sp(6, lv_msg);
  DBMS_OUTPUT.PUT_LINE('Basket 6:  ' || lv_msg);
  basket_stock_sp(16, lv_msg);
  DBMS_OUTPUT.PUT_LINE('Basket 16: ' || lv_msg);
END;
/

--DELETE FROM bb_basketitem WHERE idbasket = 16 AND idproduct = 10 AND quantity = 60;
--COMMIT;
-- ---------------------------------------------------------------------
-- REPORT 2: Shopper's total spending
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION tot_purch_sf
  (p_shopperid IN bb_basket.idshopper%TYPE)
  RETURN NUMBER
IS
  lv_total NUMBER;
BEGIN
  SELECT NVL(SUM(total), 0)        -- SUM of no rows is NULL, so NVL to 0
    INTO lv_total
    FROM bb_basket
   WHERE idshopper = p_shopperid;
  RETURN lv_total;
END tot_purch_sf;
/

SELECT idshopper, firstname, lastname, tot_purch_sf(idshopper) AS total_purchases
  FROM bb_shopper
 ORDER BY idshopper;
 
 
-- OPTIONAL: LIST button logic for the Report 2 screen (the handout's hint).
-- Empty box = all shoppers, number = one shopper, anything else = error.
-- Validation lives in the database, so Flask does not need to check it.
-- Error codes: -20020 (not a whole number), -20021 (shopper ID does not exist).
CREATE OR REPLACE PROCEDURE shopper_spend_sp
  (p_input   IN  VARCHAR2,
   p_results OUT SYS_REFCURSOR)
IS
  lv_id     bb_shopper.idshopper%TYPE;
  lv_exists NUMBER;
BEGIN
  IF TRIM(p_input) IS NULL THEN
    OPEN p_results FOR
      SELECT idshopper, firstname, lastname, tot_purch_sf(idshopper) AS total_purchases
        FROM bb_shopper
       ORDER BY idshopper;
    RETURN;
  END IF;

  IF NOT REGEXP_LIKE(TRIM(p_input), '^[0-9]+$') THEN
    RAISE_APPLICATION_ERROR(-20020, 'Shopper ID must be a whole number');
  END IF;

  lv_id := TO_NUMBER(TRIM(p_input));

  SELECT COUNT(*) INTO lv_exists FROM bb_shopper WHERE idshopper = lv_id;
  IF lv_exists = 0 THEN
    RAISE_APPLICATION_ERROR(-20021, 'Shopper ID ' || lv_id || ' does not exist');
  END IF;

  OPEN p_results FOR
    SELECT idshopper, firstname, lastname, tot_purch_sf(idshopper) AS total_purchases
      FROM bb_shopper
     WHERE idshopper = lv_id;
END shopper_spend_sp;
/

-- Tests
VARIABLE rc2 REFCURSOR
-- if empty list all
EXECUTE shopper_spend_sp(NULL, :rc2); 
PRINT rc2
-- valid enrty
EXECUTE shopper_spend_sp('22', :rc2);
PRINT rc2
--invalid entry
EXECUTE shopper_spend_sp('abc', :rc2);   -- expect ORA-20020

-- Note for front end: to fill a shopper drop-down, use
SELECT idshopper FROM bb_shopper ORDER BY idshopper;
-- Send the chosen ID (or an empty value for all shoppers) to SHOPPER_SPEND_SP.

-- ---------------------------------------------------------------------
-- REGISTER: add a new shopper
-- Error code: -20030 (username already taken)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE shopper_add_sp
  (p_first IN bb_shopper.firstname%TYPE,
   p_last  IN bb_shopper.lastname%TYPE,
   p_email IN bb_shopper.email%TYPE,
   p_user  IN bb_shopper.username%TYPE,
   p_pass  IN bb_shopper.password%TYPE)
IS
  lv_count NUMBER;
BEGIN
  SELECT COUNT(*) INTO lv_count
    FROM bb_shopper
   WHERE UPPER(username) = UPPER(p_user);

  IF lv_count > 0 THEN
    RAISE_APPLICATION_ERROR(-20030, 'Username ' || p_user || ' is already taken');
  END IF;

  INSERT INTO bb_shopper
    (idshopper, firstname, lastname, email, username, password, dtentered)
  VALUES
    (bb_shopper_seq.NEXTVAL, p_first, p_last, p_email, p_user, p_pass, SYSDATE);

  COMMIT;
END shopper_add_sp;
/

