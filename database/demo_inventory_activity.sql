-- Demo data for a PostgreSQL database initialized with 001_ddl.sql and 002_seed.sql.
-- Requires an active administrator. Use a demo/staging database.
-- For a preview, replace the final COMMIT with ROLLBACK before running the whole file.
-- The period covers the last 14 completed calendar days in Lima.
BEGIN;
SET LOCAL search_path TO public;
SET LOCAL lock_timeout TO '5s';

CREATE TEMP TABLE demo_catalog (
    sku text PRIMARY KEY,
    product_name text NOT NULL,
    category_name text NOT NULL,
    unit_price numeric(12, 2) NOT NULL,
    unit_cost numeric(12, 4) NOT NULL,
    min_stock numeric(15, 3) NOT NULL,
    closing_stock numeric(15, 3) NOT NULL,
    shelf_life_days integer,
    cadence integer NOT NULL,
    sales_offset integer NOT NULL,
    max_quantity integer NOT NULL,
    unit_abbreviation text NOT NULL,
    quantity_step numeric(15, 3) NOT NULL,
    product_id bigint,
    unit_id bigint
) ON COMMIT DROP;

INSERT INTO demo_catalog VALUES
    ('RICE',   'Arroz extra a granel',      'Abarrotes',  5.40, 3.76,  8, 2.5, 240,  2, 0, 3, 'KG',  0.5, NULL, NULL),
    ('MILK',   'Leche evaporada 400 g',     'Lácteos',    4.50, 3.12, 10,   3, 180,  2, 1, 3, 'UND', 1,   NULL, NULL),
    ('OIL',    'Aceite vegetal 1 L',        'Abarrotes',  9.80, 7.00,  8,   2, 210,  3, 0, 2, 'UND', 1,   NULL, NULL),
    ('WATER',  'Agua sin gas 625 ml',       'Bebidas',    1.80, 0.91, 10,  14, 300,  3, 1, 3, 'UND', 1,   NULL, NULL),
    ('EGGS',   'Huevos a granel',          'Abarrotes', 10.80, 8.40,  4, 5.5,  25,  4, 1, 2, 'KG',  0.5, NULL, NULL),
    ('PASTA',  'Fideos espagueti 500 g',    'Abarrotes',  3.40, 2.15,  6,  10, 240,  4, 2, 2, 'UND', 1,   NULL, NULL),
    ('YOGURT', 'Yogur bebible fresa 180 g', 'Lácteos',    2.60, 1.55,  5,   9,  10,  5, 2, 2, 'UND', 1,   NULL, NULL),
    ('COOKIE', 'Galleta de vainilla 40 g',  'Snacks',     1.30, 0.65,  6,  13, 150,  5, 3, 3, 'UND', 1,   NULL, NULL),
    ('SOAP',   'Jabón lavavajilla 300 g',   'Limpieza',   4.90, 3.10,  4,  12, NULL, 9, 1, 1, 'UND', 1,   NULL, NULL),
    ('OLIVES', 'Aceitunas verdes 200 g',    'Abarrotes',  9.20, 6.55,  4,  22, 180, 61, 4, 1, 'UND', 1,   NULL, NULL),
    ('JAM',    'Mermelada de fresa 320 g',  'Abarrotes',  8.80, 5.90,  4,  20, 210, 73, 6, 1, 'UND', 1,   NULL, NULL),
    ('TEA',    'Infusión de anís x 25',    'Abarrotes',  5.90, 3.65,  4,  18, 270, 83, 8, 1, 'UND', 1,   NULL, NULL);

CREATE TEMP TABLE demo_tickets ON COMMIT DROP AS
WITH days AS (
    SELECT (CURRENT_TIMESTAMP AT TIME ZONE 'America/Lima')::date - 14 + day_index AS business_date,
           day_index
    FROM generate_series(0, 13) AS days(day_index)
)
SELECT row_number() OVER (ORDER BY day_index, ticket_index) AS ticket_no,
       day_index / 7 AS stock_week,
       business_date + time '08:00' + make_interval(mins => 19 * ticket_index
           + (day_index * 7 + ticket_index * 3) % 17) AS sale_date,
       CASE WHEN (day_index + ticket_index) % 7 = 0 THEN 'CARD'
            WHEN (day_index + ticket_index) % 7 IN (1, 2, 3) THEN 'YAPE_PLIN'
            ELSE 'CASH' END AS payment_method,
       NULL::bigint AS sale_id
FROM days
CROSS JOIN LATERAL generate_series(1, CASE extract(isodow FROM business_date)
    WHEN 6 THEN 30 + day_index % 3
    WHEN 7 THEN 12
    WHEN 5 THEN 13
    ELSE 7 + day_index % 5 END) AS tickets(ticket_index);

CREATE TEMP TABLE demo_sale_lines ON COMMIT DROP AS
SELECT t.ticket_no, t.stock_week, c.sku,
       c.quantity_step * (1 + (t.ticket_no / 3 + c.sales_offset) % c.max_quantity) AS quantity
FROM demo_tickets t
CROSS JOIN demo_catalog c
WHERE (t.ticket_no + c.sales_offset) % c.cadence = 0;

CREATE TEMP TABLE demo_consumption_lines ON COMMIT DROP AS
SELECT entries.day_index, entries.day_index / 7 AS stock_week,
       entries.sku, entries.quantity, entries.reason
FROM (VALUES
    (0,  'MILK',  1.0, 'Desayuno del personal'),
    (3,  'WATER', 1.0, 'Agua para el personal'),
    (6,  'RICE',  0.5, 'Almuerzo del personal'),
    (9,  'SOAP',  1.0, 'Limpieza del local'),
    (13, 'EGGS',  0.5, 'Desayuno del personal')
) AS entries(day_index, sku, quantity, reason);

CREATE TEMP TABLE demo_receipts ON COMMIT DROP AS
WITH demand AS (
    SELECT stock_week, sku, sum(quantity) AS quantity
    FROM (
        SELECT stock_week, sku, quantity FROM demo_sale_lines
        UNION ALL
        SELECT stock_week, sku, quantity FROM demo_consumption_lines
    ) AS withdrawals
    GROUP BY stock_week, sku
)
SELECT weeks.stock_week, c.sku,
       coalesce(d.quantity, 0) + CASE WHEN weeks.stock_week = 1 THEN c.closing_stock ELSE 0 END AS quantity,
       NULL::bigint AS lot_id
FROM demo_catalog c
CROSS JOIN generate_series(0, 1) AS weeks(stock_week)
LEFT JOIN demand d ON d.stock_week = weeks.stock_week AND d.sku = c.sku
WHERE weeks.stock_week = 1 OR d.quantity > 0;

DO $seed$
DECLARE
    v_marker constant text := 'EE-SEED-14D-V2';
    v_start date := (CURRENT_TIMESTAMP AT TIME ZONE 'America/Lima')::date - 14;
    v_user_id bigint;
    v_supplier_id bigint;
    v_purchase_id bigint;
    v_purchase_detail_id bigint;
    v_lot_id bigint;
    v_sale_id bigint;
    v_consumption_id bigint;
    v_event_date timestamp;
    v_week integer;
    receipt record;
    ticket record;
    consumption record;
BEGIN
    -- Serialize copies of this import and reject a repeat before touching business data.
    PERFORM pg_advisory_xact_lock(hashtext('EE-SEED-14D'));
    IF EXISTS (SELECT 1 FROM sale_history WHERE action = 'CREATED' AND reason = v_marker)
        OR EXISTS (SELECT 1 FROM product WHERE barcode LIKE 'EE-DEMO-14D-V1-%')
    THEN
        RAISE EXCEPTION 'Demo data (%) already exists', v_marker;
    END IF;

    SELECT u.user_id INTO v_user_id
    FROM users u JOIN role r USING (role_id)
    WHERE u.active AND r.name = 'ADMIN'
    ORDER BY u.user_id LIMIT 1;
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'An active ADMIN user is required. Initialize the backend first.';
    END IF;

    UPDATE demo_catalog c SET unit_id = u.unit_of_measure_id
    FROM unit_of_measure u
    WHERE u.abbreviation = c.unit_abbreviation AND u.conversion_factor = 1
      AND u.type = CASE c.unit_abbreviation WHEN 'KG' THEN 'WEIGHT' ELSE 'UNIT' END;
    IF EXISTS (SELECT 1 FROM demo_catalog WHERE unit_id IS NULL) THEN
        RAISE EXCEPTION 'The KG and UND base units are required. Run database/002_seed.sql first.';
    END IF;

    -- Dedicated demo SKUs keep the generated lot balances independent of existing products.
    INSERT INTO category (name, active)
    SELECT DISTINCT category_name, true FROM demo_catalog
    ON CONFLICT (name) DO NOTHING;

    INSERT INTO product (category_id, base_unit_id, name, barcode, sale_price, min_stock, active, created_at)
    SELECT cat.category_id, c.unit_id, c.product_name, 'EE-STORE-' || c.sku,
           c.unit_price, c.min_stock, true, v_start + time '06:00'
    FROM demo_catalog c JOIN category cat ON cat.name = c.category_name;

    UPDATE demo_catalog c SET product_id = p.product_id
    FROM product p WHERE p.barcode = 'EE-STORE-' || c.sku;

    INSERT INTO supplier (name, type, active)
    VALUES ('Distribuidora Los Cedros', 'WHOLESALER', true)
    RETURNING supplier_id INTO v_supplier_id;

    FOR v_week IN 0..1 LOOP
        v_event_date := (v_start + 7 * v_week) + time '07:00';
        INSERT INTO purchase (supplier_id, user_id, purchase_date, subtotal, total, status)
        SELECT v_supplier_id, v_user_id, v_event_date,
               sum(round(r.quantity * c.unit_cost, 2)), sum(round(r.quantity * c.unit_cost, 2)), 'REGISTERED'
        FROM demo_receipts r JOIN demo_catalog c USING (sku)
        WHERE r.stock_week = v_week
        RETURNING purchase_id INTO v_purchase_id;

        FOR receipt IN
            SELECT r.*, c.product_id, c.unit_id, c.unit_cost, c.shelf_life_days
            FROM demo_receipts r JOIN demo_catalog c USING (sku)
            WHERE r.stock_week = v_week
            ORDER BY r.sku
        LOOP
            INSERT INTO purchase_detail
                (purchase_id, product_id, unit_of_measure_id, quantity, base_quantity, unit_cost, subtotal)
            VALUES (v_purchase_id, receipt.product_id, receipt.unit_id, receipt.quantity, receipt.quantity,
                    receipt.unit_cost, round(receipt.quantity * receipt.unit_cost, 2))
            RETURNING purchase_detail_id INTO v_purchase_detail_id;

            INSERT INTO lot (product_id, purchase_detail_id, lot_code, entry_date, expiration_date)
            VALUES (receipt.product_id, v_purchase_detail_id,
                    concat(to_char(v_event_date, 'YYYYMMDD'), '-', receipt.sku), v_event_date,
                    v_event_date::date + receipt.shelf_life_days)
            RETURNING lot_id INTO v_lot_id;

            UPDATE demo_receipts SET lot_id = v_lot_id
            WHERE stock_week = v_week AND sku = receipt.sku;

            INSERT INTO inventory_movement
                (product_id, lot_id, user_id, movement_type, base_quantity, purchase_detail_id, movement_date)
            VALUES (receipt.product_id, v_lot_id, v_user_id, 'PURCHASE',
                    receipt.quantity, v_purchase_detail_id, v_event_date);
        END LOOP;
    END LOOP;

    FOR ticket IN SELECT * FROM demo_tickets ORDER BY ticket_no LOOP
        INSERT INTO sale (user_id, sale_date, subtotal, discount, total, payment_method, status, created_at, updated_at)
        SELECT v_user_id, ticket.sale_date, sum(round(l.quantity * c.unit_price, 2)), 0,
               sum(round(l.quantity * c.unit_price, 2)),
               ticket.payment_method, 'CONFIRMED', ticket.sale_date, ticket.sale_date
        FROM demo_sale_lines l JOIN demo_catalog c USING (sku)
        WHERE l.ticket_no = ticket.ticket_no
        RETURNING sale_id INTO v_sale_id;

        UPDATE demo_tickets SET sale_id = v_sale_id WHERE ticket_no = ticket.ticket_no;

        WITH details AS (
            INSERT INTO sale_detail
                (sale_id, product_id, unit_of_measure_id, quantity, base_quantity, unit_price, discount, subtotal)
            SELECT v_sale_id, c.product_id, c.unit_id, l.quantity, l.quantity, c.unit_price, 0,
                   round(l.quantity * c.unit_price, 2)
            FROM demo_sale_lines l JOIN demo_catalog c USING (sku)
            WHERE l.ticket_no = ticket.ticket_no
            RETURNING sale_detail_id, product_id, base_quantity
        )
        INSERT INTO inventory_movement
            (product_id, lot_id, user_id, movement_type, base_quantity, sale_detail_id, movement_date)
        SELECT d.product_id, r.lot_id, v_user_id, 'SALE', -d.base_quantity, d.sale_detail_id,
               ticket.sale_date
        FROM details d JOIN demo_catalog c USING (product_id)
        JOIN demo_receipts r USING (sku)
        WHERE r.stock_week = ticket.stock_week;
    END LOOP;

    INSERT INTO sale_history (sale_id, user_id, action, new_data, reason, created_at)
    SELECT s.sale_id, v_user_id, 'CREATED',
           json_build_object(
               'id', s.sale_id, 'userId', v_user_id, 'userName', u.name,
               'saleDate', s.sale_date, 'subtotal', s.subtotal, 'discount', s.discount, 'total', s.total,
               'paymentMethod', s.payment_method, 'status', s.status, 'cancellationReason', s.cancellation_reason,
               'createdAt', s.created_at, 'updatedAt', s.updated_at, 'details', lines.details
           ), v_marker, s.created_at
    FROM demo_tickets t JOIN sale s USING (sale_id) JOIN users u USING (user_id)
    CROSS JOIN LATERAL (
        SELECT json_agg(json_build_object(
            'id', d.sale_detail_id, 'productId', c.product_id, 'productName', c.product_name,
            'unitOfMeasureId', c.unit_id, 'unitOfMeasureAbbreviation', c.unit_abbreviation,
            'quantity', d.quantity, 'baseQuantity', d.base_quantity, 'unitPrice', d.unit_price,
            'discount', d.discount, 'subtotal', d.subtotal
        ) ORDER BY d.sale_detail_id) AS details
        FROM sale_detail d JOIN demo_catalog c USING (product_id)
        WHERE d.sale_id = s.sale_id
    ) lines;

    FOR consumption IN
        SELECT DISTINCT day_index, stock_week, reason FROM demo_consumption_lines ORDER BY day_index
    LOOP
        v_event_date := (v_start + consumption.day_index) + time '13:00';
        INSERT INTO internal_consumption (user_id, consumption_date, reason)
        VALUES (v_user_id, v_event_date, consumption.reason)
        RETURNING internal_consumption_id INTO v_consumption_id;

        WITH details AS (
            INSERT INTO internal_consumption_detail
                (internal_consumption_id, product_id, unit_of_measure_id, quantity, base_quantity)
            SELECT v_consumption_id, c.product_id, c.unit_id, l.quantity, l.quantity
            FROM demo_consumption_lines l JOIN demo_catalog c USING (sku)
            WHERE l.day_index = consumption.day_index
            RETURNING internal_consumption_detail_id, product_id, base_quantity
        )
        INSERT INTO inventory_movement
            (product_id, lot_id, user_id, movement_type, base_quantity,
             internal_consumption_detail_id, movement_date)
        SELECT d.product_id, r.lot_id, v_user_id, 'INTERNAL_CONSUMPTION', -d.base_quantity,
               d.internal_consumption_detail_id, v_event_date
        FROM details d JOIN demo_catalog c USING (product_id)
        JOIN demo_receipts r USING (sku)
        WHERE r.stock_week = consumption.stock_week;
    END LOOP;

    IF EXISTS (
        SELECT 1
        FROM demo_receipts r JOIN demo_catalog c USING (sku)
        LEFT JOIN inventory_movement m ON m.lot_id = r.lot_id
        GROUP BY r.lot_id, r.stock_week, c.closing_stock
        HAVING sum(m.base_quantity) IS DISTINCT FROM
            CASE WHEN r.stock_week = 0 THEN 0 ELSE c.closing_stock END
    ) THEN
        RAISE EXCEPTION 'Demo lot balances do not match the planned closing stock';
    END IF;

    IF EXISTS (
        WITH daily AS (
            SELECT s.sale_date::date AS day, count(*) AS tickets, sum(s.total) AS revenue
            FROM demo_tickets t JOIN sale s USING (sale_id)
            GROUP BY s.sale_date::date
        )
        SELECT 1 FROM daily saturday CROSS JOIN daily weekday
        WHERE extract(isodow FROM saturday.day) = 6 AND extract(isodow FROM weekday.day) <> 6
          AND (saturday.tickets <= weekday.tickets OR saturday.revenue <= weekday.revenue)
    ) THEN
        RAISE EXCEPTION 'Demo Saturdays must exceed the other days in tickets and revenue';
    END IF;
END
$seed$;

SELECT s.sale_date::date AS fecha,
       extract(isodow FROM s.sale_date) = 6 AS sabado,
       count(*) AS ventas, sum(s.total) AS total_pen
FROM demo_tickets t JOIN sale s USING (sale_id)
GROUP BY s.sale_date::date, extract(isodow FROM s.sale_date)
ORDER BY fecha;

SELECT c.product_name AS producto, c.unit_abbreviation AS unidad,
       coalesce(-sum(m.base_quantity) FILTER (WHERE m.movement_type = 'SALE'), 0) AS cantidad_vendida,
       coalesce(-sum(m.base_quantity) FILTER (WHERE m.movement_type = 'INTERNAL_CONSUMPTION'), 0) AS consumo_interno,
       sum(m.base_quantity) AS stock_final,
       c.min_stock AS stock_minimo
FROM demo_catalog c JOIN inventory_movement m USING (product_id)
GROUP BY c.sku, c.product_name, c.unit_abbreviation, c.min_stock
ORDER BY unidad, cantidad_vendida DESC, producto;

COMMIT;
