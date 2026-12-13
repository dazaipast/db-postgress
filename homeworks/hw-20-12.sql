SELECT count(*) AS item_count,
       sum(stock) AS total_stock,
       sum(price * stock) AS stock_value
FROM items;

SELECT count(*) AS incoming_count
FROM incoming;

SELECT *
FROM items
ORDER BY sku;