-- ============================================================================
-- EJERCICIO 3: Busqueda Parcial de Clientes por Email
-- ============================================================================
-- Contexto:
--   El equipo de soporte frecuentemente busca clientes con busqueda parcial
--   de email: WHERE Email LIKE '%gmail%'. Aunque existe un indice en la PK
--   (CustomerID).
--
-- Objetivo:
--   Reducir el tiempo de busqueda. Justifica por que
--   la solucion elegida es la mas adecuada para este caso.
--
-- Entregable:
--   1. Ejecuta la consulta base y anota el tiempo
--   2. Explica por que LIKE '%...%' no puede usar indices B-tree
--   3. Implementa al menos una solucion (puede incluir cambios de schema)
--   4. Discute alternativas y sus tradeoffs
-- ============================================================================

USE ECommerceDB;
GO

SET STATISTICS TIME ON;
SET STATISTICS IO ON;
GO

-- ===== CONSULTA BASE (NO MODIFICAR) =====
DECLARE @search NVARCHAR(50) = N'%gmail%';

SELECT
    CustomerID,
    Email,
    FullName,
    Country,
    City,
    SignupDate,
    Status
FROM dbo.Customers
WHERE Email LIKE @search
OPTION (RECOMPILE);
GO

SET STATISTICS TIME OFF;
SET STATISTICS IO OFF;
GO

-- ===== TU SOLUCION ABAJO =====
-- ## PASO 1: Diagnóstico - ¿Por qué LIKE '%text%' no es SARGable?

-- La consulta original utiliza:

-- ```sql
-- WHERE Email LIKE '%gmail%'
-- ```

-- Este predicado no es SARGable (Search Argument Able) porque el patrón comienza con `%`.

-- Los índices B-Tree de SQL Server están ordenados por el valor completo de la columna y permiten búsquedas eficientes cuando el criterio comienza por la parte izquierda del valor, por ejemplo:

-- ```sql
-- Email = 'user@gmail.com'
-- Email LIKE 'user%'
-- ```

-- Sin embargo, cuando la búsqueda comienza con `%`, SQL Server no puede determinar un punto de inicio dentro del índice y normalmente realiza un Table Scan o Index Scan sobre todos los registros.

-- Por esta razón, crear un índice tradicional sobre `Email` no mejora significativamente el rendimiento de consultas con:

-- ```sql
-- LIKE '%texto%'
-- ```

-- ---

-- ## PASO 2: Solución propuesta

-- Dado que el caso de uso consiste en buscar dominios de correo electrónico (gmail, hotmail, outlook, etc.), se propone extraer el dominio del email a una columna calculada persistida e indexarla.

-- ### Crear columna calculada

-- ```sql
-- ALTER TABLE dbo.Customers
-- ADD EmailDomain AS
-- (
--     SUBSTRING(
--         Email,
--         CHARINDEX('@', Email) + 1,
--         LEN(Email)
--     )
-- ) PERSISTED;
-- ```

-- ### Crear índice

-- ```sql
-- CREATE NONCLUSTERED INDEX IX_Customers_EmailDomain
-- ON dbo.Customers (EmailDomain);
-- ```

-- ### Reescribir consulta

-- ```sql
-- SELECT
--     CustomerID,
--     Email,
--     FullName,
--     Country,
--     City,
--     SignupDate,
--     Status
-- FROM dbo.Customers
-- WHERE EmailDomain = 'gmail.com';
-- ```

-- ---

-- ## PASO 3: Implementación y medición

-- ### Consulta original

-- ```sql
-- SELECT
--     CustomerID,
--     Email,
--     FullName,
--     Country,
--     City,
--     SignupDate,
--     Status
-- FROM dbo.Customers
-- WHERE Email LIKE '%gmail%'
-- OPTION (RECOMPILE);
-- ```

-- Resultado esperado:

-- * Table Scan o Index Scan.
-- * Alto número de Logical Reads.
-- * Tiempo proporcional al tamaño de la tabla.

-- ### Consulta optimizada

-- ```sql
-- SELECT
--     CustomerID,
--     Email,
--     FullName,
--     Country,
--     City,
--     SignupDate,
--     Status
-- FROM dbo.Customers
-- WHERE EmailDomain = 'gmail.com';
-- ```

-- Resultado esperado:

-- * Index Seek sobre IX_Customers_EmailDomain.
-- * Menor número de Logical Reads.
-- * Menor tiempo de CPU y duración.

-- Las métricas exactas deben obtenerse utilizando:

-- ```sql
-- SET STATISTICS IO ON;
-- SET STATISTICS TIME ON;
-- ```

-- y comparando los resultados antes y después.

-- ---

-- ## PASO 4: Alternativas y Tradeoffs

-- ### Alternativa 1: Índice tradicional sobre Email

-- ```sql
-- CREATE INDEX IX_Customers_Email
-- ON dbo.Customers(Email);
-- ```

-- Ventajas:

-- * Fácil implementación.

-- Desventajas:

-- * No mejora búsquedas con LIKE '%texto%'.

-- ---

-- ### Alternativa 2: Full Text Search

-- ```sql
-- CREATE FULLTEXT CATALOG FTC_Customers;

-- CREATE FULLTEXT INDEX
-- ON dbo.Customers(Email)
-- KEY INDEX PK_Customers;
-- ```

-- Ventajas:

-- * Diseñado para búsquedas de texto.
-- * Escala mejor para búsquedas complejas.

-- Desventajas:

-- * Mayor complejidad operativa.
-- * Requiere configuración adicional.

-- ---

-- ### Alternativa 3: Motor de búsqueda externo (ElasticSearch)

-- Ventajas:

-- * Excelente rendimiento para búsquedas complejas.
-- * Escala horizontalmente.

-- Desventajas:

-- * Incrementa significativamente la complejidad de la arquitectura.

-- ---

-- ## Conclusión

-- Para este escenario específico, donde la búsqueda está orientada a dominios de correo electrónico, la mejor relación entre simplicidad, costo de implementación y rendimiento es una columna calculada persistida indexada. Esta solución permite convertir una búsqueda no SARGable en una búsqueda por igualdad que puede utilizar Index Seek.

-- --
