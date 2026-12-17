-- ============================================================================
-- QINVENTARIO: nuevo parametro @descripcion (busqueda por texto del articulo)
-- ----------------------------------------------------------------------------
-- Contexto:
--   * Antes la consulta solo aceptaba 2 parametros usados por la app:
--     @criterio (codigo / codigo de fabrico) y @serie_lote. @almacen existia
--     pero la app no lo enviaba.
--   * Ahora se anade un TERCER campo de busqueda: la descripcion del articulo.
--   * Combinacion: AND independiente. Si los 3 estan vacios, el SP devuelve
--     todo (la app valida antes de disparar para no hacer el escaneo completo).
--   * Coincidencia: CONTIENE (%texto%), escapando los comodines % _ [ para que
--     el texto se interprete literal.
--
-- Orden de despliegue (regla del proyecto): SQL PRIMERO, luego codigo.
--   1) Respaldo del SP actual  -> sql/backup/QINVENTARIO_antes_descripcion.sql
--   2) Aplicar este patch      -> dev (192.168.1.100) y luego prod (192.168.1.251)
--   3) Recien desplegar app.js / views/index.ejs
--
-- NOTA: @descripcion es VARCHAR(100) a proposito: la columna AR_CDESCRI es
-- varchar(60), asi que un texto de mas de 60 simplemente no diera resultados
-- (sin error por truncado en el lado de la app).
-- ============================================================================

CREATE PROCEDURE [dbo].[QINVENTARIO]
    @criterio AS VARCHAR(50) = '',
    @serie_lote AS VARCHAR(50) = '',
    @almacen AS VARCHAR(50) = '',
    @descripcion AS VARCHAR(100) = ''        -- NUEVO: descripcion del articulo (contiene)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT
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

        -- Flag: indica si el articulo maneja serie/lote
        -- 1 = Si maneja serie/lote (AR_CFLOTE='S' OR AR_CFSERIE='S')
        -- 0 = No maneja serie/lote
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
        -- NUEVO: descripcion del articulo (contiene, escapando % _ [ )
        AND (@descripcion = '' OR @descripcion IS NULL OR
             A.AR_CDESCRI LIKE '%' +
               REPLACE(REPLACE(REPLACE(@descripcion, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%')
        AND ISNULL(
                CASE
                    WHEN (A.AR_CFLOTE = 'S' OR A.AR_CFSERIE = 'S') THEN B.SR_NSKDIS
                    ELSE C.SK_NSKDIS
                END, 0) > 0

    ORDER BY ID_ALM, MARCA, CODIGO, EXISTENCIA, SERIE_LOTE

END
