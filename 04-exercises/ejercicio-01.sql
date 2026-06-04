-- ============================================================================
-- EJERCICIO 1: Reporte de Ventas Mensuales
-- ============================================================================
-- Contexto:
--   El CFO necesita un reporte de ventas por categoria y mes para el ultimo
--   ano. 
--
-- Objetivo:
--   Optimizar la consulta para que ejecute en el menor tiempo posible.
--
-- Entregable:
--   1. Ejecuta la consulta base y anota el tiempo con SET STATISTICS TIME ON
--   2. Analiza el plan de ejecucion real (incluye el XML o captura)
--   3. Implementa tu solucion (indices, reescritura, etc.)
--   4. Vuelve a ejecutar y anota el nuevo tiempo
--   5. Documenta tu razonamiento como comentarios en este archivo
-- ============================================================================

USE ECommerceDB;
GO

SET STATISTICS TIME ON;
SET STATISTICS IO ON;
GO

-- ===== CONSULTA BASE (NO MODIFICAR) =====
SELECT
    p.CategoryID,
    c.CategoryName,
    YEAR(o.OrderDate)  AS OrderYear,
    MONTH(o.OrderDate) AS OrderMonth,
    SUM(oi.LineTotal)  AS TotalVentas,
    COUNT_BIG(DISTINCT o.OrderID) AS NumOrdenes,
    SUM(oi.Quantity)    AS UnidadesVendidas
FROM dbo.Orders o
INNER JOIN dbo.OrderItems oi ON o.OrderID = oi.OrderID
INNER JOIN dbo.Products p ON oi.ProductID = p.ProductID
INNER JOIN dbo.Categories c ON p.CategoryID = c.CategoryID
WHERE o.OrderDate >= '2024-01-01'
  AND o.OrderDate <  '2025-01-01'
GROUP BY
    p.CategoryID,
    c.CategoryName,
    YEAR(o.OrderDate),
    MONTH(o.OrderDate)
ORDER BY
    OrderYear,
    OrderMonth,
    p.CategoryID;
GO

SET STATISTICS TIME OFF;
SET STATISTICS IO OFF;
GO

-- ===== TU SOLUCION ABAJO =====
-- PASO 1: Diagnostico del plan de ejecucion
--   (Explica que observas: table scans, key lookups, hash joins, etc.)
--   PLAN SIN INDICES (costo estimado total = 101.8, plan paralelo):
--   - 4 Clustered Index Scan: Orders, OrderItems, Products y Categories.
--     NO hay Key Lookups: el optimizador escanea las tablas y las une con
--     Hash Match, estrategia tipica de una agregacion masiva.
--   - Operador dominante: Clustered Index Scan de OrderItems, costo 73.75
--     (~72% del plan). Es el verdadero cuello de botella (recorre la PK de 15M).
--   - Orders: Clustered Index Scan (costo ~20). Al no existir indice por
--     OrderDate, lee la tabla completa y aplica el filtro de fecha DESPUES,
--     en vez de hacer Seek al rango de 2024.
--   - 3 Hash Match (joins) + 1 Hash Match (Aggregate) + Sort final +
--     Gather Streams (paralelismo).
--
--   PLAN CON INDICES (costo estimado total = 60.9, ~40% menos):
--   - Orders: Clustered Index Scan -> Index Seek en IX_Orders_OrderDate.
--     Costo del acceso a Orders: 20 -> 3.2.
--   - OrderItems: pasa a Index Scan sobre el indice CUBRIENTE
--     IX_OrderItems_OrderID_Cover. Costo 73.75 -> 50.2. Sigue siendo scan (la
--     consulta necesita TODAS las filas del rango, no hay seek posible), pero
--     recorre paginas angostas del indice en vez del clustered ancho.
--   - Aparece un Adaptive Join (SQL Server 2022) que elige hash vs nested
--     loops en tiempo de ejecucion.
--
--   NOTA SOBRE SARGability: el WHERE ya esta bien escrito (rango >= / <, sin
--   envolver OrderDate en una funcion) y YEAR()/MONTH() solo aparece en
--   SELECT/GROUP BY (post-filtro). El problema no era la consulta, era la
--   ausencia de indices.
--
-- PASO 2: Indices creados (si aplica)
-- IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_Orders_OrderDate' AND object_id = OBJECT_ID('dbo.Orders'))
--     DROP INDEX IX_Orders_OrderDate ON dbo.Orders;
-- IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_OrderItems_OrderID_Cover' AND object_id = OBJECT_ID('dbo.OrderItems'))
--     DROP INDEX IX_OrderItems_OrderID_Cover ON dbo.OrderItems;
-- GO
 
-- -- (a) Convierte el Scan de fecha en Seek por rango (Orders: costo 20 -> 3.2).
-- --     OrderID viaja "gratis" en el indice por ser la clave del clustered.
-- CREATE NONCLUSTERED INDEX IX_Orders_OrderDate
--     ON dbo.Orders (OrderDate);
-- GO
 
-- -- (b) Indice CUBRIENTE en OrderItems. Permite recorrer paginas angostas en vez
-- --     del clustered ancho de 15M (costo del acceso 73.75 -> 50.2). Clave OrderID
-- --     para el join; INCLUDE de exactamente lo que la consulta agrega.
-- CREATE NONCLUSTERED INDEX IX_OrderItems_OrderID_Cover
--     ON dbo.OrderItems (OrderID)
--     INCLUDE (ProductID, Quantity, LineTotal);
-- GO
 
-- --   Indice descartado a proposito:
-- --   - Products(CategoryID): el join es por ProductID (ya PK clustered) y su
-- --     scan cuesta apenas 4.56; la ganancia seria marginal. Menos indices =
-- --     menos costo de escritura/mantenimiento.
 
-- UPDATE STATISTICS dbo.Orders;
-- UPDATE STATISTICS dbo.OrderItems;
-- GO
--
-- PASO 3: Consulta optimizada (si requiere reescritura)
--   NO requiere reescritura. La misma consulta base, con los indices, pasa de
--   costo estimado 101.8 a 60.9.
--
-- PASO 4: Resultado (tiempo antes / tiempo despues)

--                          | CPU time | Elapsed | Logical reads OrderItems
--   ANTES  (sin indices)   |  8054 ms |  534 ms |  99045
--   DESPUES(con indices)   |  6146 ms |  476 ms |  65842
--   Mejora                 |  1.31x   |  1.12x  |  1.50x
--
--   Lectura de resultados:
--   - El indice cubriente de OrderItems redujo las lecturas logicas ~33% y el
--     CPU ~24%, y el costo estimado del plan bajo de 101.8 a 60.9 (~40%).
--   - La mejora en tiempo transcurrido es menor (~11%) porque, resuelto el
--     acceso, el costo residual lo domina la AGREGACION: COUNT_BIG(DISTINCT
--     OrderID) + Sort del GROUP BY, que no se eliminan con indices.
--   - El plan es altamente paralelo (CPU >> elapsed): el CPU total se suma
--     entre nucleos, por eso 8054 ms de CPU frente a 534 ms de reloj.
--   - Verificado en el plan post-indices: Orders hace Index Seek (ya no Scan)
--     y OrderItems usa el indice cubriente (ya no la PK clustered ancha).
--
