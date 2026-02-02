-- ============================================================================
-- SCRIPT SIMPLIFICADO: Optimización rápida sin migración completa
-- Usa: Para casos donde se necesita mantener compatibilidad con la tabla original
-- ============================================================================

-- 1. CREAR TABLA MEJORADA CON ÍNDICES
-- ============================================================================
CREATE TABLE EcommerceDataOptimized (
    InvoiceID       BIGINT IDENTITY(1,1) PRIMARY KEY CLUSTERED,
    InvoiceNo       VARCHAR(20) NOT NULL UNIQUE,
    StockCode       VARCHAR(20) NOT NULL,
    Description     NVARCHAR(255) NOT NULL,
    Quantity        INT NOT NULL CHECK (Quantity > 0),
    InvoiceDate     DATETIME NOT NULL CHECK (InvoiceDate > '2000-01-01'),
    UnitPrice       DECIMAL(10,2) NOT NULL CHECK (UnitPrice >= 0),
    CustomerID      INT NOT NULL,
    Country         NVARCHAR(100) NOT NULL,
    LineTotal       AS (Quantity * UnitPrice) PERSISTED,
    CreatedDate     DATETIME DEFAULT GETDATE()
);
GO

-- 2. CREAR ÍNDICES CRÍTICOS
-- ============================================================================

-- Búsquedas por fecha (análisis temporal)
CREATE NONCLUSTERED INDEX IX_EcommerceOptimized_InvoiceDate 
    ON EcommerceDataOptimized(InvoiceDate DESC)
    INCLUDE (CustomerID, StockCode, Quantity, UnitPrice);

-- Búsquedas por cliente
CREATE NONCLUSTERED INDEX IX_EcommerceOptimized_CustomerID 
    ON EcommerceDataOptimized(CustomerID)
    INCLUDE (InvoiceDate, LineTotal);

-- Búsquedas por producto
CREATE NONCLUSTERED INDEX IX_EcommerceOptimized_StockCode 
    ON EcommerceDataOptimized(StockCode)
    INCLUDE (Quantity, UnitPrice, LineTotal);

-- Búsquedas por país
CREATE NONCLUSTERED INDEX IX_EcommerceOptimized_Country 
    ON EcommerceDataOptimized(Country)
    INCLUDE (CustomerID, LineTotal, InvoiceDate);

-- Índice compuesto para análisis complejos
CREATE NONCLUSTERED INDEX IX_EcommerceOptimized_Composite 
    ON EcommerceDataOptimized(Country, InvoiceDate DESC)
    INCLUDE (CustomerID, StockCode, Quantity, UnitPrice, LineTotal);

GO

-- 3. COPIAR DATOS DESDE TABLA ORIGINAL
-- ============================================================================
-- (Ejecutar primero el BULK INSERT del archivo original para llenar EcommerceData)

IF OBJECT_ID('EcommerceData') IS NOT NULL
BEGIN
    INSERT INTO EcommerceDataOptimized 
        (InvoiceNo, StockCode, Description, Quantity, InvoiceDate, UnitPrice, CustomerID, Country)
    SELECT 
        InvoiceNo, 
        StockCode, 
        Description, 
        Quantity, 
        InvoiceDate, 
        UnitPrice, 
        CustomerID, 
        Country
    FROM EcommerceData
    WHERE InvoiceNo IS NOT NULL
      AND StockCode IS NOT NULL
      AND Quantity > 0
      AND UnitPrice >= 0;
END
GO

-- 4. ACTUALIZAR ESTADÍSTICAS
-- ============================================================================
UPDATE STATISTICS EcommerceDataOptimized;
GO

-- 5. VERIFICACIÓN DE DATOS
-- ============================================================================
SELECT 
    'EcommerceDataOptimized' AS Tabla,
    COUNT(*) AS TotalFilas,
    COUNT(DISTINCT InvoiceNo) AS FacturasUnicas,
    COUNT(DISTINCT CustomerID) AS ClientesUnicos,
    COUNT(DISTINCT StockCode) AS ProductosUnicos,
    COUNT(DISTINCT Country) AS PaisesUnicos
FROM EcommerceDataOptimized;
GO

-- 6. VISTAS RÁPIDAS PARA ANÁLISIS
-- ============================================================================

-- Vista: Top 20 clientes por ingresos
CREATE VIEW vw_TopCustomers AS
SELECT TOP 20
    CustomerID,
    Country,
    COUNT(DISTINCT InvoiceNo) AS NumFacturas,
    SUM(LineTotal) AS IngresoTotal,
    ROUND(AVG(LineTotal), 2) AS PromLineTotal,
    MIN(InvoiceDate) AS PrimeraCompra,
    MAX(InvoiceDate) AS UltimaCompra
FROM EcommerceDataOptimized
GROUP BY CustomerID, Country
ORDER BY IngresoTotal DESC;
GO

-- Vista: Top 30 productos más vendidos
CREATE VIEW vw_TopSellingProducts AS
SELECT TOP 30
    StockCode,
    Description,
    SUM(Quantity) AS CantidadVendida,
    COUNT(DISTINCT InvoiceNo) AS TimesOrdered,
    SUM(LineTotal) AS IngresoTotal,
    ROUND(AVG(UnitPrice), 2) AS PrecioPromedio,
    MAX(UnitPrice) AS PrecioMax,
    MIN(UnitPrice) AS PrecioMin
FROM EcommerceDataOptimized
GROUP BY StockCode, Description
ORDER BY IngresoTotal DESC;
GO

-- Vista: Ventas por país
CREATE VIEW vw_SalesByCountry AS
SELECT 
    Country,
    COUNT(DISTINCT CustomerID) AS ClientesUnicos,
    COUNT(DISTINCT InvoiceNo) AS NumFacturas,
    SUM(Quantity) AS CantidadTotal,
    SUM(LineTotal) AS IngresoTotal,
    ROUND(AVG(LineTotal), 2) AS PromLineTotal,
    ROUND(AVG(Quantity), 2) AS PromCantidad
FROM EcommerceDataOptimized
GROUP BY Country;
GO

-- Vista: Análisis temporal (ventas por mes)
CREATE VIEW vw_MonthlySales AS
SELECT 
    YEAR(InvoiceDate) AS [Year],
    MONTH(InvoiceDate) AS [Month],
    DATEFROMPARTS(YEAR(InvoiceDate), MONTH(InvoiceDate), 1) AS MonthStart,
    COUNT(DISTINCT InvoiceNo) AS NumFacturas,
    COUNT(DISTINCT CustomerID) AS ClientesActivos,
    SUM(LineTotal) AS VentasMensuales,
    ROUND(AVG(LineTotal), 2) AS PromLineTotal,
    MIN(InvoiceDate) AS PrimeraVenta,
    MAX(InvoiceDate) AS UltimaVenta
FROM EcommerceDataOptimized
GROUP BY YEAR(InvoiceDate), MONTH(InvoiceDate);
GO

-- 7. FUNCIONES ÚTILES
-- ============================================================================

-- Función: Obtener ventas de un cliente en período específico
CREATE FUNCTION fn_CustomerSalesPeriod(
    @CustomerID INT,
    @StartDate DATETIME,
    @EndDate DATETIME
)
RETURNS TABLE
AS
RETURN (
    SELECT 
        CustomerID,
        Country,
        COUNT(DISTINCT InvoiceNo) AS NumFacturas,
        COUNT(DISTINCT StockCode) AS ProductosComprados,
        SUM(Quantity) AS CantidadTotal,
        SUM(LineTotal) AS VentasTotal,
        ROUND(AVG(LineTotal), 2) AS PromLineTotal
    FROM EcommerceDataOptimized
    WHERE CustomerID = @CustomerID
      AND InvoiceDate BETWEEN @StartDate AND @EndDate
    GROUP BY CustomerID, Country
);
GO

-- Función: Obtener ventas de un producto en período específico
CREATE FUNCTION fn_ProductSalesPeriod(
    @StockCode VARCHAR(20),
    @StartDate DATETIME,
    @EndDate DATETIME
)
RETURNS TABLE
AS
RETURN (
    SELECT 
        StockCode,
        Description,
        COUNT(DISTINCT InvoiceNo) AS NumOrdenes,
        SUM(Quantity) AS CantidadVendida,
        SUM(LineTotal) AS IngresoTotal,
        ROUND(AVG(UnitPrice), 2) AS PrecioPromedio,
        MIN(UnitPrice) AS PrecioMin,
        MAX(UnitPrice) AS PrecioMax
    FROM EcommerceDataOptimized
    WHERE StockCode = @StockCode
      AND InvoiceDate BETWEEN @StartDate AND @EndDate
    GROUP BY StockCode, Description
);
GO

-- 8. PROCEDIMIENTO: LIMPIAR DATOS INVÁLIDOS
-- ============================================================================
CREATE PROCEDURE sp_CleanupInvalidData
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Eliminar registros con valores nulos críticos
    DELETE FROM EcommerceDataOptimized
    WHERE InvoiceNo IS NULL
       OR StockCode IS NULL
       OR CustomerID IS NULL
       OR Country IS NULL;
    
    -- Eliminar registros con cantidades negativas
    DELETE FROM EcommerceDataOptimized
    WHERE Quantity <= 0 OR UnitPrice < 0;
    
    -- Eliminar fechas inválidas
    DELETE FROM EcommerceDataOptimized
    WHERE InvoiceDate < '2000-01-01';
    
    PRINT 'Limpieza de datos completada.';
    UPDATE STATISTICS EcommerceDataOptimized;
END;
GO

-- 9. CONSULTAS DE ANÁLISIS RÁPIDAS
-- ============================================================================

-- Consulta 1: Resumen general
PRINT '========== RESUMEN GENERAL ==========';
SELECT 
    COUNT(*) AS TotalRegistros,
    COUNT(DISTINCT InvoiceNo) AS TotalFacturas,
    COUNT(DISTINCT CustomerID) AS TotalClientes,
    COUNT(DISTINCT StockCode) AS TotalProductos,
    COUNT(DISTINCT Country) AS TotalPaises,
    SUM(LineTotal) AS IngresoTotal,
    MIN(InvoiceDate) AS FechaPrimeraVenta,
    MAX(InvoiceDate) AS FechaUltimaVenta,
    DATEDIFF(DAY, MIN(InvoiceDate), MAX(InvoiceDate)) AS DiasDatos
FROM EcommerceDataOptimized;
GO

-- Consulta 2: Performance de índices
SELECT TOP 10
    OBJECT_NAME(i.object_id) AS Tabla,
    i.name AS NombreIndice,
    s.user_seeks AS Búsquedas,
    s.user_scans AS Escaneos,
    s.user_lookups AS Lookups,
    s.user_updates AS Actualizaciones,
    (s.user_seeks + s.user_scans + s.user_lookups) AS TotalUsos
FROM sys.indexes i
    LEFT JOIN sys.dm_db_index_usage_stats s ON i.object_id = s.object_id 
        AND i.index_id = s.index_id 
        AND s.database_id = DB_ID()
WHERE OBJECT_NAME(i.object_id) = 'EcommerceDataOptimized'
ORDER BY TotalUsos DESC;
GO

-- Consulta 3: Fragmentación de índices
SELECT 
    OBJECT_NAME(ips.object_id) AS Tabla,
    i.name AS NombreIndice,
    ROUND(ips.avg_fragmentation_in_percent, 2) AS Fragmentacion,
    CASE 
        WHEN ips.avg_fragmentation_in_percent < 10 THEN 'OK'
        WHEN ips.avg_fragmentation_in_percent < 30 THEN 'REORGANIZAR'
        ELSE 'REBUILD'
    END AS Accion
FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
    INNER JOIN sys.indexes i ON ips.object_id = i.object_id 
        AND ips.index_id = i.index_id
WHERE OBJECT_NAME(ips.object_id) = 'EcommerceDataOptimized'
    AND ips.index_id > 0
ORDER BY ips.avg_fragmentation_in_percent DESC;
GO

-- 10. COMPARAR PERFORMANCE: ANTES vs DESPUÉS
-- ============================================================================
PRINT '========== BENCHMARK DE PERFORMANCE ==========';

-- Benchmark 1: Top 10 clientes (sin índice vs con índice)
SET STATISTICS TIME ON;

SELECT TOP 10
    CustomerID,
    Country,
    COUNT(DISTINCT InvoiceNo) AS NumFacturas,
    SUM(LineTotal) AS IngresoTotal
FROM EcommerceDataOptimized
GROUP BY CustomerID, Country
ORDER BY IngresoTotal DESC;

SET STATISTICS TIME OFF;
GO

-- Benchmark 2: Búsqueda por rango de fechas
SET STATISTICS TIME ON;

SELECT 
    COUNT(*) AS Facturas,
    SUM(LineTotal) AS VentasTotal
FROM EcommerceDataOptimized
WHERE InvoiceDate BETWEEN '2011-01-01' AND '2011-12-31';

SET STATISTICS TIME OFF;
GO

-- 11. RECOMENDACIONES DE MAINTENANCE
-- ============================================================================
PRINT '========== PLAN DE MANTENIMIENTO RECOMENDADO ==========';
PRINT 'Ejecutar semanal: EXEC sp_updatestats;';
PRINT 'Ejecutar mensual: ALTER INDEX ALL ON EcommerceDataOptimized REBUILD;';
PRINT 'Monitorear: fragmentación de índices (DMV sys.dm_db_index_physical_stats)';
GO
