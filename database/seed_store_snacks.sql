-- Run on the initialized store database, including after demo_inventory_activity.sql.
-- Sample prices in PEN per package. Existing product names and SKUs are skipped.
-- For a dry run, replace the final COMMIT with ROLLBACK before running the whole file.
BEGIN;
SET LOCAL search_path TO public;
SET LOCAL lock_timeout TO '5s';

CREATE TEMP TABLE snack_seed (
    barcode text PRIMARY KEY,
    product_name text NOT NULL,
    sale_price numeric(12, 2) NOT NULL,
    unit_cost numeric(12, 4) NOT NULL,
    quantity integer NOT NULL,
    min_stock integer NOT NULL,
    shelf_life_days integer NOT NULL,
    added boolean NOT NULL DEFAULT false
) ON COMMIT DROP;

INSERT INTO snack_seed (barcode, product_name, sale_price, unit_cost, quantity, min_stock, shelf_life_days)
VALUES
    ('EE-SNACK-CUATES',  'Cuates picantes',         2.00, 1.35, 36, 10, 105),
    ('EE-SNACK-CHEETOS', 'Cheetos de queso',        2.50, 1.70, 32, 10, 120),
    ('EE-SNACK-DORITOS', 'Doritos sabor nacho',     2.80, 1.95, 26,  8, 115),
    ('EE-SNACK-LAYS',    'Papas Lay''s clásicas',   2.50, 1.72, 24,  8,  95),
    ('EE-SNACK-PIQUEO',  'Piqueo Snax',             3.30, 2.35, 18,  6, 100),
    ('EE-SNACK-CHIFLES', 'Chifles salados',         2.20, 1.40, 20,  6,  80),
    ('EE-SNACK-OREO',    'Galletas Oreo',           2.20, 1.48, 28,  8, 140),
    ('EE-SNACK-SODA',    'Galletas Soda Field',     1.50, 0.96, 25,  8, 135),
    ('EE-SNACK-SUBLIME', 'Chocolate Sublime clásico', 2.20, 1.50, 24, 8, 130),
    ('EE-SNACK-MANI',    'Maní tostado salado',     1.80, 1.10, 16,  5,  90);

DO $seed$
DECLARE
    stock_entry constant timestamp := CURRENT_TIMESTAMP AT TIME ZONE 'America/Lima';
    admin_id bigint;
    package_unit_id bigint;
    snack_category_id bigint;
    distributor_id bigint;
    new_purchase_id bigint;
    new_purchase_detail_id bigint;
    new_product_id bigint;
    new_lot_id bigint;
    item record;
BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('EE-SNACK-CATALOG'));

    -- Preserve existing products, including products that have price or stock of their own.
    DELETE FROM snack_seed s
    WHERE EXISTS (
        SELECT 1 FROM product p
        WHERE p.barcode = s.barcode OR lower(btrim(p.name)) = lower(s.product_name)
    );
    IF NOT EXISTS (SELECT 1 FROM snack_seed) THEN
        RAISE NOTICE 'El catálogo ya contiene todos los snacks de este archivo.';
        RETURN;
    END IF;

    SELECT u.user_id INTO admin_id
    FROM users u JOIN role r USING (role_id)
    WHERE u.active AND r.name = 'ADMIN'
    ORDER BY u.user_id LIMIT 1;
    IF admin_id IS NULL THEN
        RAISE EXCEPTION 'Se requiere un usuario ADMIN activo.';
    END IF;

    SELECT unit_of_measure_id INTO package_unit_id FROM unit_of_measure
    WHERE abbreviation = 'UND' AND type = 'UNIT' AND conversion_factor = 1;
    IF package_unit_id IS NULL THEN
        RAISE EXCEPTION 'Falta la unidad UND. Ejecuta database/002_seed.sql primero.';
    END IF;

    INSERT INTO category (name, active)
    VALUES ('Snacks', true)
    ON CONFLICT (name) DO NOTHING;

    SELECT category_id INTO snack_category_id FROM category WHERE name = 'Snacks' AND active;
    IF snack_category_id IS NULL THEN
        RAISE EXCEPTION 'La categoría Snacks está desactivada.';
    END IF;

    SELECT supplier_id INTO distributor_id FROM supplier
    WHERE name = 'Distribuidora Los Cedros' AND active
    ORDER BY supplier_id LIMIT 1;

    INSERT INTO purchase (supplier_id, user_id, purchase_date, subtotal, total, status)
    SELECT distributor_id, admin_id, stock_entry,
           sum(round(quantity * unit_cost, 2)), sum(round(quantity * unit_cost, 2)), 'REGISTERED'
    FROM snack_seed
    RETURNING purchase_id INTO new_purchase_id;

    FOR item IN SELECT * FROM snack_seed ORDER BY barcode LOOP
        INSERT INTO product (category_id, base_unit_id, name, barcode, sale_price, min_stock, active, created_at)
        VALUES (snack_category_id, package_unit_id, item.product_name, item.barcode, item.sale_price,
                item.min_stock, true, stock_entry)
        RETURNING product_id INTO new_product_id;

        INSERT INTO purchase_detail
            (purchase_id, product_id, unit_of_measure_id, quantity, base_quantity, unit_cost, subtotal)
        VALUES (new_purchase_id, new_product_id, package_unit_id, item.quantity, item.quantity, item.unit_cost,
                round(item.quantity * item.unit_cost, 2))
        RETURNING purchase_detail_id INTO new_purchase_detail_id;

        INSERT INTO lot (product_id, purchase_detail_id, lot_code, entry_date, expiration_date)
        VALUES (new_product_id, new_purchase_detail_id, to_char(stock_entry, 'YYYYMMDD') || '-' || item.barcode,
                stock_entry, stock_entry::date + item.shelf_life_days)
        RETURNING lot_id INTO new_lot_id;

        INSERT INTO inventory_movement
            (product_id, lot_id, user_id, movement_type, base_quantity, purchase_detail_id, movement_date)
        VALUES (new_product_id, new_lot_id, admin_id, 'PURCHASE', item.quantity, new_purchase_detail_id, stock_entry);

        UPDATE snack_seed SET added = true WHERE barcode = item.barcode;
    END LOOP;
END
$seed$;

SELECT product_name AS producto, sale_price AS precio_pen, quantity AS unidades_ingresadas
FROM snack_seed
WHERE added
ORDER BY producto;

COMMIT;
