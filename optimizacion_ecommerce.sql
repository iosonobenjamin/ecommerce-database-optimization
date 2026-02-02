-- ============================================================================
-- OPTIMIZACIÓN DE BASE DE DATOS DE E-COMMERCE
-- Base de datos normalizada con índices, constraints y vistas analíticas
-- ============================================================================

-- 1. ELIMINAR TABLA ANTIGUA
-- ============================================================================
DROP TABLE IF EXISTS EcommerceData;
GO

-- 2. CREAR TABLA DE PAÍSES
-- ============================================================================
CREATE TABLE Countries (
    CountryID       INT IDENTITY(1,1) PRIMARY KEY CLUSTERED,
    CountryName     NVARCHAR(100) NOT NULL UNIQUE,
    CreatedDate     DATETIME DEFAULT GETDATE()
);
GO

-- 3. CREAR TABLA DE CLIENTES
-- ============================================================================
CREATE TABLE Customers (
    CustomerID      INT PRIMARY KEY CLUSTERED,
    CountryID       INT NOT NULL,
    CreatedDate     DATETIME DEFAULT GETDATE(),
    CONSTRAINT FK_Customers_Countries FOREIGN KEY (CountryID) 
        REFERENCES Countries(CountryID)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
);
GO

-- 4. CREAR TABLA DE PRODUCTOS
-- ============================================================================
CREATE TABLE Products (
    StockCode       VARCHAR(20) PRIMARY KEY CLUSTERED,
    Description     NVARCHAR(255) NOT NULL,
    CreatedDate     DATETIME DEFAULT GETDATE()
);
GO

-- 5. CREAR TABLA DE FACTURAS (NORMALIZADA)
-- ============================================================================
CREATE TABLE Invoices (
    InvoiceID       BIGINT IDENTITY(1,1) PRIMARY KEY CLUSTERED,
    InvoiceNo       VARCHAR(20) NOT NULL UNIQUE,
    CustomerID      INT NOT NULL,
    InvoiceDate     DATETIME NOT NULL,
    CreatedDate     DATETIME DEFAULT GETDATE(),
    CONSTRAINT FK_Invoices_Customers FOREIGN KEY (CustomerID) 
        REFERENCES Customers(CustomerID)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,
    CONSTRAINT CHK_InvoiceDate CHECK (InvoiceDate > '2000-01-01')
);
GO

-- 6. CREAR TABLA DE DETALLES DE FACTURAS
-- ============================================================================
CREATE TABLE InvoiceDetails (
    InvoiceDetailID BIGINT IDENTITY(1,1) PRIMARY KEY CLUSTERED,
    InvoiceID       BIGINT NOT NULL,
    StockCode       VARCHAR(20) NOT NULL,
    Quantity        INT NOT NULL,
    UnitPrice       DECIMAL(10,2) NOT NULL,
    LineTotal       AS (Quantity * UnitPrice) PERSISTED,
    CreatedDate     DATETIME DEFAULT GETDATE(),
    CONSTRAINT FK_InvoiceDetails_Invoices FOREIGN KEY (InvoiceID) 
        REFERENCES Invoices(InvoiceID)
        ON DELETE CASCADE
        ON UPDATE CASCADE,
    CONSTRAINT FK_InvoiceDetails_Products FOREIGN KEY (StockCode) 
        REFERENCES Products(StockCode)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,
    CONSTRAINT CHK_Quantity CHECK (Quantity > 0),
    CONSTRAINT CHK_UnitPrice CHECK (UnitPrice >= 0)
);
GO

-- 7. ÍNDICES PARA MEJORA DE RENDIMIENTO
-- ============================================================================

-- Índices en Customers
CREATE NONCLUSTERED INDEX IX_Customers_CountryID 
    ON Customers(CountryID)
    INCLUDE (CreatedDate);

-- Índices en Invoices
CREATE NONCLUSTERED INDEX IX_Invoices_InvoiceDate 
    ON Invoices(InvoiceDate DESC)
    INCLUDE (CustomerID, InvoiceNo);

CREATE NONCLUSTERED INDEX IX_Invoices_CustomerID 
    ON Invoices(CustomerID)
    INCLUDE (InvoiceDate, InvoiceNo);

-- Índices en InvoiceDetails
CREATE NONCLUSTERED INDEX IX_InvoiceDetails_StockCode 
    ON InvoiceDetails(StockCode)
    INCLUDE (Quantity, UnitPrice);

CREATE NONCLUSTERED INDEX IX_InvoiceDetails_InvoiceID 
    ON InvoiceDetails(InvoiceID)
    INCLUDE (StockCode, Quantity);

-- Índice compuesto para búsquedas comunes
CREATE NONCLUSTERED INDEX IX_InvoiceDetails_Composite 
    ON InvoiceDetails(InvoiceID, StockCode)
    INCLUDE (Quantity, UnitPrice, LineTotal);

GO

-- 8. CREAR VISTA: DATOS COMPLETOS DE TRANSACCIONES
-- ============================================================================
CREATE VIEW vw_TransactionComplete AS
SELECT 
    i.InvoiceID,
    i.InvoiceNo,
    i.InvoiceDate,
    c.CustomerID,
    co.CountryName,
    id.StockCode,
    p.Description AS ProductDescription,
    id.Quantity,
    id.UnitPrice,
    id.LineTotal,
    YEAR(i.InvoiceDate) AS [Year],
    MONTH(i.InvoiceDate) AS [Month],
    QUARTER(i.InvoiceDate) AS [Quarter]
FROM Invoices i
    INNER JOIN Customers c ON i.CustomerID = c.CustomerID
    INNER JOIN Countries co ON c.CountryID = co.CountryID
    INNER JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
    INNER JOIN Products p ON id.StockCode = p.StockCode;
GO

-- 9. CREAR VISTA: RESUMEN POR CLIENTE
-- ============================================================================
CREATE VIEW vw_CustomerSummary AS
SELECT 
    c.CustomerID,
    co.CountryName,
    COUNT(DISTINCT i.InvoiceID) AS TotalInvoices,
    COUNT(DISTINCT i.InvoiceDate) AS UniqueDates,
    SUM(id.LineTotal) AS TotalSpent,
    AVG(id.LineTotal) AS AvgLineValue,
    MIN(i.InvoiceDate) AS FirstPurchase,
    MAX(i.InvoiceDate) AS LastPurchase,
    DATEDIFF(DAY, MIN(i.InvoiceDate), MAX(i.InvoiceDate)) AS DaysSinceFirstPurchase
FROM Customers c
    INNER JOIN Countries co ON c.CountryID = co.CountryID
    LEFT JOIN Invoices i ON c.CustomerID = i.CustomerID
    LEFT JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
GROUP BY c.CustomerID, co.CountryName;
GO

-- 10. CREAR VISTA: TOP PRODUCTOS
-- ============================================================================
CREATE VIEW vw_TopProducts AS
SELECT 
    p.StockCode,
    p.Description,
    COUNT(DISTINCT id.InvoiceID) AS TimesSold,
    SUM(id.Quantity) AS TotalQuantitySold,
    SUM(id.LineTotal) AS TotalRevenue,
    AVG(id.UnitPrice) AS AvgPrice,
    MAX(id.UnitPrice) AS MaxPrice,
    MIN(id.UnitPrice) AS MinPrice
FROM Products p
    LEFT JOIN InvoiceDetails id ON p.StockCode = id.StockCode
GROUP BY p.StockCode, p.Description;
GO

-- 11. FUNCIÓN: CALCULAR VENTAS POR PERÍODO
-- ============================================================================
CREATE FUNCTION fn_SalesByPeriod (
    @StartDate DATETIME,
    @EndDate DATETIME
)
RETURNS TABLE
AS
RETURN (
    SELECT 
        c.CustomerID,
        co.CountryName,
        COUNT(DISTINCT i.InvoiceID) AS InvoiceCount,
        SUM(id.LineTotal) AS TotalSales,
        AVG(id.UnitPrice) AS AvgUnitPrice
    FROM Invoices i
        INNER JOIN Customers c ON i.CustomerID = c.CustomerID
        INNER JOIN Countries co ON c.CountryID = co.CountryID
        INNER JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
    WHERE i.InvoiceDate BETWEEN @StartDate AND @EndDate
    GROUP BY c.CustomerID, co.CountryName
);
GO

-- 12. PROCEDIMIENTO: MIGRAR DATOS DESDE TABLA ORIGINAL
-- ============================================================================
CREATE PROCEDURE sp_MigrateFromRawData (
    @SourceTable NVARCHAR(128) = 'EcommerceRawData'
)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- Insertar países únicos
        INSERT INTO Countries (CountryName)
        SELECT DISTINCT Country
        FROM (SELECT CAST([Country] AS NVARCHAR(100)) AS Country 
              FROM OPENROWSET(BULK 'C:\ecommerce-database-optimization\E-Commerce Data db.csv',
                            FORMATFILE='...') AS t1) src
        WHERE Country NOT IN (SELECT CountryName FROM Countries);

        -- Insertar productos únicos
        INSERT INTO Products (StockCode, Description)
        SELECT DISTINCT [StockCode], [Description]
        FROM (SELECT CAST([StockCode] AS VARCHAR(20)) AS StockCode,
                     CAST([Description] AS NVARCHAR(255)) AS Description
              FROM OPENROWSET(BULK 'C:\ecommerce-database-optimization\E-Commerce Data db.csv',
                            FORMATFILE='...') AS t1) src
        WHERE StockCode NOT IN (SELECT StockCode FROM Products);

        -- Insertar clientes únicos
        INSERT INTO Customers (CustomerID, CountryID)
        SELECT DISTINCT CAST([CustomerID] AS INT), 
               (SELECT TOP 1 CountryID FROM Countries WHERE CountryName = CAST([Country] AS NVARCHAR(100)))
        FROM (SELECT CAST([CustomerID] AS INT) AS CustomerID,
                     CAST([Country] AS NVARCHAR(100)) AS Country
              FROM OPENROWSET(BULK 'C:\ecommerce-database-optimization\E-Commerce Data db.csv',
                            FORMATFILE='...') AS t1) src
        WHERE CustomerID NOT IN (SELECT CustomerID FROM Customers);

        -- Insertar facturas
        INSERT INTO Invoices (InvoiceNo, CustomerID, InvoiceDate)
        SELECT DISTINCT CAST([InvoiceNo] AS VARCHAR(20)), 
               CAST([CustomerID] AS INT),
               CAST([InvoiceDate] AS DATETIME)
        FROM (SELECT CAST([InvoiceNo] AS VARCHAR(20)) AS InvoiceNo,
                     CAST([CustomerID] AS INT) AS CustomerID,
                     CAST([InvoiceDate] AS DATETIME) AS InvoiceDate
              FROM OPENROWSET(BULK 'C:\ecommerce-database-optimization\E-Commerce Data db.csv',
                            FORMATFILE='...') AS t1) src
        WHERE InvoiceNo NOT IN (SELECT InvoiceNo FROM Invoices);

        -- Insertar detalles de facturas
        INSERT INTO InvoiceDetails (InvoiceID, StockCode, Quantity, UnitPrice)
        SELECT i.InvoiceID,
               CAST([StockCode] AS VARCHAR(20)),
               CAST([Quantity] AS INT),
               CAST([UnitPrice] AS DECIMAL(10,2))
        FROM (SELECT CAST([InvoiceNo] AS VARCHAR(20)) AS InvoiceNo,
                     CAST([StockCode] AS VARCHAR(20)) AS StockCode,
                     CAST([Quantity] AS INT) AS Quantity,
                     CAST([UnitPrice] AS DECIMAL(10,2)) AS UnitPrice
              FROM OPENROWSET(BULK 'C:\ecommerce-database-optimization\E-Commerce Data db.csv',
                            FORMATFILE='...') AS t1) src
        INNER JOIN Invoices i ON src.InvoiceNo = i.InvoiceNo;

        COMMIT TRANSACTION;
        PRINT 'Migración completada exitosamente.';
    END TRY
    BEGIN CATCH
        ROLLBACK TRANSACTION;
        PRINT 'Error durante migración: ' + ERROR_MESSAGE();
    END CATCH
END;
GO

-- 13. CREAR TABLA TEMPORAL PARA BULK INSERT
-- ============================================================================
CREATE TABLE EcommerceRawData (
    InvoiceNo       VARCHAR(20),
    StockCode       VARCHAR(20),
    Description     NVARCHAR(255),
    Quantity        INT,
    InvoiceDate     DATETIME,
    UnitPrice       DECIMAL(10,2),
    CustomerID      INT,
    Country         NVARCHAR(100)
);
GO

-- 14. INSERTAR DATOS DESDE CSV
-- ============================================================================
BULK INSERT EcommerceRawData
FROM 'C:\ecommerce-database-optimization\E-Commerce Data db.csv'
WITH (
    FIRSTROW = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR = '\n',
    TABLOCK
);
GO

-- 15. VERIFICAR CARGA DE DATOS
-- ============================================================================
SELECT 'EcommerceRawData' AS [Tabla], COUNT(*) AS [Total Filas] FROM EcommerceRawData
UNION ALL
SELECT 'Countries', COUNT(*) FROM Countries
UNION ALL
SELECT 'Customers', COUNT(*) FROM Customers
UNION ALL
SELECT 'Products', COUNT(*) FROM Products
UNION ALL
SELECT 'Invoices', COUNT(*) FROM Invoices
UNION ALL
SELECT 'InvoiceDetails', COUNT(*) FROM InvoiceDetails;
GO

-- 16. MIGRAR DATOS A TABLAS NORMALIZADAS
-- ============================================================================

-- Insertar países
INSERT INTO Countries (CountryName)
SELECT DISTINCT Country FROM EcommerceRawData
WHERE Country NOT IN (SELECT CountryName FROM Countries);
GO

-- Insertar productos
INSERT INTO Products (StockCode, Description)
SELECT DISTINCT StockCode, Description FROM EcommerceRawData
WHERE StockCode NOT IN (SELECT StockCode FROM Products);
GO

-- Insertar clientes
INSERT INTO Customers (CustomerID, CountryID)
SELECT DISTINCT e.CustomerID, c.CountryID
FROM EcommerceRawData e
INNER JOIN Countries c ON e.Country = c.CountryName
WHERE e.CustomerID NOT IN (SELECT CustomerID FROM Customers);
GO

-- Insertar facturas
INSERT INTO Invoices (InvoiceNo, CustomerID, InvoiceDate)
SELECT DISTINCT e.InvoiceNo, e.CustomerID, e.InvoiceDate
FROM EcommerceRawData e
WHERE e.InvoiceNo NOT IN (SELECT InvoiceNo FROM Invoices);
GO

-- Insertar detalles de facturas
INSERT INTO InvoiceDetails (InvoiceID, StockCode, Quantity, UnitPrice)
SELECT i.InvoiceID, e.StockCode, e.Quantity, e.UnitPrice
FROM EcommerceRawData e
INNER JOIN Invoices i ON e.InvoiceNo = i.InvoiceNo
WHERE NOT EXISTS (
    SELECT 1 FROM InvoiceDetails id 
    WHERE id.InvoiceID = i.InvoiceID 
    AND id.StockCode = e.StockCode
);
GO

-- 17. ACTUALIZAR ESTADÍSTICAS
-- ============================================================================
UPDATE STATISTICS Countries;
UPDATE STATISTICS Customers;
UPDATE STATISTICS Products;
UPDATE STATISTICS Invoices;
UPDATE STATISTICS InvoiceDetails;
GO

-- 18. VERIFICACIÓN FINAL Y CONSULTAS ANALÍTICAS
-- ============================================================================
PRINT '========== RESUMEN DE BASE DE DATOS OPTIMIZADA ==========';
GO

SELECT 'Tabla' AS [Objeto], COUNT(*) AS [Registros]
FROM Countries
UNION ALL
SELECT 'Clientes', COUNT(*) FROM Customers
UNION ALL
SELECT 'Productos', COUNT(*) FROM Products
UNION ALL
SELECT 'Facturas', COUNT(*) FROM Invoices
UNION ALL
SELECT 'Detalles Factura', COUNT(*) FROM InvoiceDetails;
GO

-- TOP 10 CLIENTES POR INGRESOS
SELECT TOP 10
    c.CustomerID,
    co.CountryName,
    COUNT(DISTINCT i.InvoiceID) AS NumFacturas,
    SUM(id.LineTotal) AS IngresoTotal,
    ROUND(AVG(id.LineTotal), 2) AS PromLineTotal
FROM Customers c
    INNER JOIN Countries co ON c.CountryID = co.CountryID
    INNER JOIN Invoices i ON c.CustomerID = i.CustomerID
    INNER JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
GROUP BY c.CustomerID, co.CountryName
ORDER BY IngresoTotal DESC;
GO

-- TOP 10 PRODUCTOS MÁS VENDIDOS
SELECT TOP 10
    p.StockCode,
    p.Description,
    SUM(id.Quantity) AS CantidadVendida,
    SUM(id.LineTotal) AS IngresoProducto,
    ROUND(AVG(id.UnitPrice), 2) AS PrecioPromedio
FROM Products p
    LEFT JOIN InvoiceDetails id ON p.StockCode = id.StockCode
GROUP BY p.StockCode, p.Description
ORDER BY IngresoProducto DESC;
GO

-- VENTAS POR PAÍS
SELECT TOP 15
    co.CountryName,
    COUNT(DISTINCT c.CustomerID) AS NumClientes,
    COUNT(DISTINCT i.InvoiceID) AS NumFacturas,
    SUM(id.LineTotal) AS VentasTotales,
    ROUND(AVG(id.LineTotal), 2) AS PromLineTotal
FROM Countries co
    INNER JOIN Customers c ON co.CountryID = c.CountryID
    INNER JOIN Invoices i ON c.CustomerID = i.CustomerID
    INNER JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
GROUP BY co.CountryName
ORDER BY VentasTotales DESC;
GO

-- ANÁLISIS TEMPORAL - VENTAS POR MES
SELECT
    YEAR(i.InvoiceDate) AS [Año],
    MONTH(i.InvoiceDate) AS [Mes],
    COUNT(DISTINCT i.InvoiceID) AS NumFacturas,
    COUNT(DISTINCT c.CustomerID) AS ClientesActivos,
    SUM(id.LineTotal) AS VentasMensuales,
    ROUND(AVG(id.UnitPrice), 2) AS PrecioPromedio
FROM Invoices i
    INNER JOIN Customers c ON i.CustomerID = c.CustomerID
    INNER JOIN InvoiceDetails id ON i.InvoiceID = id.InvoiceID
GROUP BY YEAR(i.InvoiceDate), MONTH(i.InvoiceDate)
ORDER BY [Año], [Mes];
GO

-- CLEANUP: ELIMINAR TABLA TEMPORAL (opcional)
-- DROP TABLE EcommerceRawData;
