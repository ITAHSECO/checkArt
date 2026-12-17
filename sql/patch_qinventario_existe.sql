-- ============================================================================
-- QINVENTARIO: nueva columna 'Existe' (badge Existe / No Existe)
-- ----------------------------------------------------------------------------
-- Pedido:
--   * Notificar con un badge si el articulo existe o no en AL0007ARTI.
--   * Existe = 1 si esta registrado en AL0007ARTI. Si no hay datos en las
--     otras tablas (AL0007STOC / AL0007SERI) se devuelve EXISTENCIA = 0.
--   * Existe = 0 si NO esta registrado: se devuelve una fila con todo en 0.
--
-- El SP queda con TRES ramas (UNION ALL) que son mutuamente excluyentes, asi
-- que no puede haber filas duplicadas:
--
--   Rama 1 (Existe = 1): articulos con EXISTENCIA > 0.
--       -> IDENTICA al SP original: mismo WHERE, mismos filtros, mismo volumen
--          y mismo rendimiento. Solo se le agrega la columna Existe.
--
--   Rama 2 (Existe = 1): articulo REGISTRADO pero SIN existencia alguna.
--       -> Solo si se busco su codigo EXACTO (@criterio = AR_CCODIGO o
--          AR_CCODIG2). Devuelve UNA UNICA fila colapsada (sin desglose de
--          series/almacenes) con EXISTENCIA = 0.
--       -> Por que una sola fila: hay articulos con hasta 1379 series; si se
--          abriera el desglose, buscar '21895-1386' pasaria de 353 filas /
--          23 s a 1379 filas / 82 s. Con la fila colapsada es 1 fila / ~40 ms.
--
--   Rama 3 (Existe = 0): articulo NO registrado en AL0007ARTI.
--       -> Solo si se busco por codigo y ese codigo no existe (ni por prefijo
--          en AR_CCODIGO ni en AR_CCODIG2). Devuelve UNA fila con todo en 0.
--       -> Por descripcion no se inventa codigo: ahi sigue saliendo
--          "No se encontraron resultados".
--
-- Orden de despliegue: SQL PRIMERO, luego codigo.
--   1) Respaldo previo -> sql/backup/QINVENTARIO_antes_existe.sql
--   2) Aplicar en dev (192.168.1.100) y luego en prod (192.168.1.251)
--   3) Recien desplegar app.js / views/index.ejs
-- ============================================================================

ALTER PROCEDURE [dbo].[QINVENTARIO]
    @criterio AS VARCHAR(50) = '',
    @serie_lote AS VARCHAR(50) = '',
    @almacen AS VARCHAR(50) = '',
    @descripcion AS VARCHAR(100) = ''
AS
BEGIN
    SET NOCOUNT ON;

    SELECT * FROM (

        -- =================== RAMA 1: con existencia > 0 (Existe = 1) ===================
        -- Igual que el SP original, mas la columna Existe.
        SELECT DISTINCT
            CASE WHEN EXISTS (SELECT 1 FROM AL0007ARTI X WHERE X.AR_CCODIGO = A.AR_CCODIGO)
                 THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END AS 'Existe',

            ISNULL(
                CASE
                    WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN B.SR_CALMA
                    ELSE C.SK_CALMA
                END, '0'
            ) AS 'ID_ALM',

            ISNULL(
                CASE
                    WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN ALM_B.A1_CDESCRI
                    ELSE ALM_C.A1_CDESCRI
                END, 'SIN ALMACEN'
            ) AS 'ALMACEN',

            ISNULL(D.TG_CCLAVE, '-') AS 'ID_MARCA',
            ISNULL(D.TG_CDESCRI, 'NO.MARCA') AS 'MARCA',
            ISNULL(E.TG_CCLAVE, 'NO.CAT') AS 'ID_CATEGORIA',
            E.TG_CDESCRI AS 'CATEGORIA',

            RTRIM(A.AR_CCODIGO) AS 'CODIGO',
            ISNULL(RTRIM(A.AR_CCODIG2), 'NO.COD.FAB') AS 'COD.FAB',

            ISNULL(
                CASE
                    WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN B.SR_NSKDIS
                    ELSE C.SK_NSKDIS
                END, 0
            ) AS 'EXISTENCIA',

            A.AR_CDESCRI AS 'ARTICULO',
            A.AR_CUNIDAD AS 'CUNIDAD',

            CASE 
                WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN 
                    ISNULL(LTRIM(RTRIM(B.SR_CSERIE)), '-')
                ELSE '-'
            END AS 'SERIE_LOTE',

            ISNULL(CONVERT(VARCHAR(10), B.SR_DFECVEN, 103), '') AS 'VCTO',
            dbo.FECHAVENCIDA(B.SR_DFECVEN) AS 'VENCIDO',
            dbo.fn_ContarMovimientosArticulo(A.AR_CCODIGO) AS 'NumMov',
            '' AS 'UBICACION',
            '' AS 'CONTEO',

            CASE 
                WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN 1
                ELSE 0
            END AS 'MANEJA_SERIE_LOTE'

        FROM AL0007ARTI A

        LEFT JOIN AL0007SERI B 
            ON A.AR_CCODIGO = B.SR_CCODIGO 
            AND (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S')

        LEFT JOIN AL0007STOC C 
            ON A.AR_CCODIGO = C.SK_CCODIGO 
            AND (A.AR_CFLOTE = 'N' AND A.AR_CFSERIE = 'N')

        LEFT JOIN AL0007ALMA ALM_B ON B.SR_CALMA = ALM_B.A1_CALMA
        LEFT JOIN AL0007ALMA ALM_C ON C.SK_CALMA = ALM_C.A1_CALMA

        LEFT JOIN AL0007TABL D ON D.TG_CCOD = 'V7' AND A.AR_CMARCA = D.TG_CCLAVE 
        LEFT JOIN AL0007TABL E ON E.TG_CCOD = '38' AND A.AR_CFAMILI = E.TG_CCLAVE 

        WHERE 
            (A.AR_CCODIGO LIKE @criterio + '%' OR A.AR_CCODIG2 LIKE @criterio + '%')
            AND (@serie_lote = '' OR @serie_lote IS NULL OR B.SR_CSERIE = @serie_lote)
            AND (@almacen = '' OR @almacen IS NULL OR 
                 (CASE 
                     WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN ALM_B.A1_CDESCRI 
                     ELSE ALM_C.A1_CDESCRI 
                  END) = @almacen)
            AND (@descripcion = '' OR @descripcion IS NULL OR
                 A.AR_CDESCRI LIKE '%' +
                   REPLACE(REPLACE(REPLACE(@descripcion, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%')
            AND ISNULL(
                    CASE
                        WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN B.SR_NSKDIS
                        ELSE C.SK_NSKDIS
                    END, 0) > 0

        UNION ALL

        -- ========= RAMA 2: registrado en AL0007ARTI pero SIN existencia (Existe = 1) =========
        -- Solo por codigo exacto. UNA sola fila colapsada (sin series/almacenes).
        SELECT
            CAST(1 AS bit) AS 'Existe',
            '' AS 'ID_ALM',
            '' AS 'ALMACEN',
            ISNULL(D.TG_CCLAVE, '-') AS 'ID_MARCA',
            ISNULL(D.TG_CDESCRI, 'NO.MARCA') AS 'MARCA',
            ISNULL(E.TG_CCLAVE, 'NO.CAT') AS 'ID_CATEGORIA',
            E.TG_CDESCRI AS 'CATEGORIA',
            RTRIM(A.AR_CCODIGO) AS 'CODIGO',
            ISNULL(RTRIM(A.AR_CCODIG2), 'NO.COD.FAB') AS 'COD.FAB',
            0 AS 'EXISTENCIA',
            A.AR_CDESCRI AS 'ARTICULO',
            A.AR_CUNIDAD AS 'CUNIDAD',
            '-' AS 'SERIE_LOTE',
            '' AS 'VCTO',
            CAST(0 AS bit) AS 'VENCIDO',
            dbo.fn_ContarMovimientosArticulo(A.AR_CCODIGO) AS 'NumMov',
            '' AS 'UBICACION',
            '' AS 'CONTEO',
            CASE 
                WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN 1
                ELSE 0
            END AS 'MANEJA_SERIE_LOTE'
        FROM AL0007ARTI A
        LEFT JOIN AL0007TABL D ON D.TG_CCOD = 'V7' AND A.AR_CMARCA = D.TG_CCLAVE 
        LEFT JOIN AL0007TABL E ON E.TG_CCOD = '38' AND A.AR_CFAMILI = E.TG_CCLAVE 
        WHERE @criterio <> ''
          AND (A.AR_CCODIGO = @criterio OR A.AR_CCODIG2 = @criterio)
          AND NOT EXISTS (SELECT 1 FROM AL0007SERI B
                          WHERE B.SR_CCODIGO = A.AR_CCODIGO AND ISNULL(B.SR_NSKDIS, 0) > 0)
          AND NOT EXISTS (SELECT 1 FROM AL0007STOC C
                          WHERE C.SK_CCODIGO = A.AR_CCODIGO AND ISNULL(C.SK_NSKDIS, 0) > 0)

        UNION ALL

        -- ========= RAMA 3: NO registrado en AL0007ARTI (Existe = 0) =========
        SELECT
            CAST(0 AS bit) AS 'Existe',
            '' AS 'ID_ALM',
            '' AS 'ALMACEN',
            '' AS 'ID_MARCA',
            '' AS 'MARCA',
            '' AS 'ID_CATEGORIA',
            '' AS 'CATEGORIA',
            RTRIM(@criterio) AS 'CODIGO',
            '' AS 'COD.FAB',
            0 AS 'EXISTENCIA',
            '' AS 'ARTICULO',
            '' AS 'CUNIDAD',
            '-' AS 'SERIE_LOTE',
            '' AS 'VCTO',
            CAST(0 AS bit) AS 'VENCIDO',
            0 AS 'NumMov',
            '' AS 'UBICACION',
            '' AS 'CONTEO',
            0 AS 'MANEJA_SERIE_LOTE'
        WHERE @criterio <> ''
          AND NOT EXISTS (SELECT 1 FROM AL0007ARTI X
                          WHERE X.AR_CCODIGO LIKE @criterio + '%'
                             OR X.AR_CCODIG2 LIKE @criterio + '%')

    ) AS R
    ORDER BY ID_ALM, MARCA, CODIGO, EXISTENCIA, SERIE_LOTE

END
