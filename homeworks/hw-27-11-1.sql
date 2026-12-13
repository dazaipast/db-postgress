SELECT delivery_id, product_id, product_title, quantity, unit_price
FROM delivery_lines_1nf
WHERE product_id = 201
ORDER BY delivery_id;