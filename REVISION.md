# Revisión de `checkArt` — diagnóstico (2026-11-10)

> **Estado:** solo diagnóstico. No se modificó ningún código.
> **Objetivo final del usuario:** integrar `checkArt` en **AHINTRA** y **AHROBOT** una vez
> consolidados los cambios pendientes.

---

## 1. Qué es

Mini-app **independiente**: Express 5 + EJS + mssql, puerto `9001`.
Formulario de consulta de artículos en almacén que ejecuta el SP `QINVENTARIO` y pinta
los resultados en DataTables (Bootstrap 5).

```
checkArt/
├── app.js               # 69 líneas: GET / + POST /consultar -> execute('QINVENTARIO')
├── views/index.ejs      # formulario + tabla DataTables
├── package.json         # express@5, ejs@6, mssql@12, dotenv, nodemon
├── .env                 # ⚠️ trackeado en su repo (ver §4)
├── .gitignore           # solo "node_modules"
├── readme.md            # "#Sistema Interno ALMACEN MODULO APOYO AL CONTROL"
└── .git/                # repo PROPIO: github.com/ITAHSECO/checkArt.git (main)
```

**Repo anidado** dentro del monorepo `ahintra` (3 commits: `c5fe2cf`, `d00a1b3`, `5d3bc8d`;
working tree limpio, todo pusheado).

---

## 2. Verificado en BD (solo lectura)

Servidores reales del proyecto: **`192.168.1.100` (dev)** y **`192.168.1.251` (prod)**, BD `rsfaccar`.

| Chequeo | Resultado |
|---|---|
| `QINVENTARIO` existe | ✅ en `.100` (dev) y `.251` (prod) |
| ¿Es solo lectura? | ✅ sin `INSERT`/`UPDATE`/`DELETE`/`MERGE`/`EXEC` |
| Parámetros | `@criterio varchar(50)=''`, `@serie_lote varchar(50)=''`, `@almacen varchar(50)=''` → pasar solo los 2 que envía `app.js` **funciona** |
| Las 9 columnas del mapa de `app.js` | ✅ existen todas en el SP: `ALMACEN, MARCA, CATEGORIA, CODIGO, COD.FAB, EXISTENCIA, ARTICULO, SERIE_LOTE, VENCIDO` |
| Ejecución con criterio real (`28414`) | ✅ 3 filas en **278 ms** |
| Ejecución con criterio vacío (`''`) | ⚠️ **4016 filas en 32 039 ms** |
| `.env` cubierto por el `.gitignore` **raíz** de `ahintra` | ✅ (`git check-ignore` → `.gitignore:2:.env  checkArt/.env`) |

---

## 3. 🔴 Bloqueantes

1. **`.env` apunta a `192.168.1.250` y ese servidor no responde** (timeout a `:1433`).
   La app **no conecta tal como está**. Cambiar a `DB_SERVER=192.168.1.251` (prod) o
   `192.168.1.100` (dev).
2. **Consulta vacía = 4016 filas en 32 s.** El formulario permite enviar sin criterio y
   dispara un escaneo enorme (timeout de navegador / saturación). Exigir criterio o un
   mínimo de caracteres.

---

## 4. 🔒 Seguridad (requiere acción, no se hizo nada)

3. **La contraseña de `sa` está commiteada y pusheada a GitHub.**
   - `checkArt/.gitignore` solo contiene `node_modules` → `.env` **está trackeado**.
   - `git show origin/main:.env` la contiene (`DB_USER=sa`, `DB_PASSWORD=...`).
   - Remoto: `https://github.com/ITAHSECO/checkArt.git`.

   **Pendiente (requiere confirmación del usuario):**
   - [ ] Añadir `.env` al `.gitignore` de `checkArt` y eliminarlo del historial
         (`git filter-repo` o BFG) + `force push` → afecta a todos los clones.
   - [ ] **Rotar la contraseña de `sa`** (queda en el historial mientras no se limpie).
   - [ ] Mejor aún: crear un usuario de **solo lectura** para esta consulta y no usar `sa`.

4. Los errores crudos de SQL se pintan en la vista. Está escapado con `<%= %>` (no hay
   XSS), pero sí expone detalle interno del servidor.

---

## 5. 🟡 Calidad / mantenimiento

| # | Hallazgo | Sugerencia |
|---|---|---|
| 5 | `sql.connect(dbConfig)` en **cada** request | Crear el pool una vez al arranque |
| 6 | El mapa descarta 9 columnas del SP: `CUNIDAD`, **`VCTO` (fecha vencimiento)**, `UBICACION`, `CONTEO`, `NumMov`, `MANEJA_SERIE_LOTE`, `ID_ALM`, `ID_MARCA`, `ID_CATEGORIA` | ¿`VCTO` no sirve para el control de vencidos? |
| 7 | `nodemon` en `dependencies` | Pasarlo a `devDependencies` |
| 8 | `readme.md` = `#Sistema...` (sin espacio → no se renderiza) y sin instrucciones | Documentar `npm install` / `npm run dev` / `.env` |
| 9 | `console.log('Datos filtrados:', JSON.stringify(datos[0]))` → imprime `undefined` si no hay filas | Guard con `datos[0]` |
| 10 | Sin `node_modules` (no instalado) | `npm install` |
| 11 | Sin autenticación ni rate limit | Depende de dónde quede al integrar (¿detrés de la sesión de AHINTRA?) |
| 12 | Puerto fijo `9001` | Ir por config o por la ruta de AHINTRA |

---

## 6. ⚠️ Cuidado con git (antes de integrar)

- `checkArt/` es un **repo anidado**: `git add checkArt` desde `ahintra` crea un *gitlink*
  (modo `160000`, submódulo roto) y **no** sube los archivos.
- Para integrarlo hay que decidir primero:
  - **(A)** eliminar `checkArt/.git` y absorber los archivos en el monorepo `ahintra`
    (los commits del repo externo se pierden como historia; se puede conservar el remoto
    como referencia), o
  - **(B)** dejarlo como submódulo (no recomendado: ya se quiere unificar en AHINTRA).

---

## 7. Ruta propuesta de integración (pendiente de análisis)

Objetivo: que la consulta de artículos viva dentro de AHINTRA (y reutilice AHROBOT si aplica),
en vez de una app aparte en el puerto 9001.

Puntos a resolver durante el análisis:

1. **¿Quién ejecuta el SP?** Lo natural: el endpoint en **AHROBOT** (donde ya está la capa
   de BD/`getDB` y el pool) y **AHINTRA** solo consume la vista/ruta, como el resto de los
   módulos (`/acuconsulta`, `/ftedita`).
2. **¿Reutilizar el pool y la sesión** de AHINTRA (login/permisos) en vez de app suelta.
3. **Limpieza**: pool único, criterio obligatorio, mostrar `VCTO`/`CUNIDAD` si sirve,
   mover `nodemon` a devDeps, arreglar `readme`.
4. **Seguridad**: usuario de solo lectura, `.env` fuera del historial.
5. **Orden**: consolidar cambios → integrar → recién ahí retirar el repo `checkArt`.

---

## 8. Checks rápidos para re-verificar

```bash
# ¿El SP sigue ahí y es solo lectura?
# (script Temp\opencode\checkart_sp2.js / checkart_sp3.js)
node checkart_sp2.js 192.168.1.251      # params + definición
node checkart_sp3.js 192.168.1.251 28414 # ejecución real + mapa vs columnas

# ¿El .env sigue fuera de git?
git check-ignore -v checkArt/.env

# ¿Sigue commiteado en el repo externo?
git -C checkArt show origin/main:.env
```

---

## 9. Cambios aplicados (2026-11-10) — 3er parametro: descripcion

Pedido: *"la consulta recibe 2 parametros, deseo añadir un tercero: la descripcion del
articulo; la busqueda sigue disparandose con el boton de busqueda"*.

Decisiones tomadas por el usuario: **AND independiente**, **coincidencia que contiene**,
**exigir al menos 1 criterio**.

### 9.1 SQL (primero, como manda la regla de despliegue)

| Archivo | Qué hace |
|---|---|
| `sql/patch_qinventario_descripcion.sql` | `ALTER PROCEDURE QINVENTARIO` + `@descripcion VARCHAR(100) = ''` y condición `AND` en el `WHERE` |
| `sql/backup/QINVENTARIO_antes_descripcion.sql` | respaldo de la definición original (dev) |
| `sql/backup/QINVENTARIO_antes_descripcion_192_168_1_100.sql` | respaldo antes del `ALTER` en dev |

- El `WHERE` nuevo escapa los comodines (`[` → `[[]`, `%` → `[%]`, `_` → `[_]`) para que
  el texto se interprete **literal**.
- `@descripcion` es `VARCHAR(100)` a propósito: `AR_CDESCRI` es `varchar(60)`, así que un
  texto más largo simplemente no da resultados (sin error por truncado).
- **Aplicado y confirmado en dev** `192.168.1.100` (sha1 `92834397…`, respaldo previo).
- **Pendiente en prod** `192.168.1.251` → ejecutar el mismo patch (con respaldo previo)
  **antes** de desplegar el código.

Pruebas previas (transacción + `ROLLBACK`, sin persistir): compila, `@descripcion` filtra
(31 filas con `CATETER`, todas contienen el texto), compatibilidad hacia atras sin el
parámetro (la app vieja sigue funcionando), AND combinado (`05` + `CATETER` → 8 filas),
escape de `50%` y `[`, 0 filas con texto inexistente, y **rollback efectivo** (sha1
idéntico al original).

### 9.2 Código

| Archivo | Cambio |
|---|---|
| `app.js` | lee `txtDescripcion`, lo envía como `descripcion`, valida criterio mínimo antes de tocar la BD, `descripcion` en ambos `render`, y guard en el `console.log` de `datos[0]` |
| `views/index.ejs` | 4º bloque de formulario `DESCRIPCIÓN DEL ARTÍCULO` (`maxlength=60`), 3 columnas de 3 + botón, aviso `msgValidacion` y JS que **impide el submit si los 3 campos están vacíos** (el botón sigue siendo el disparador) |

### 9.3 E2E (`Temp\opencode\test_checkart_e2e.js`, app real por HTTP contra dev)

**13/13 pruebas OK**: campo nuevo en `GET /`, campos viejos conservados, validación en
cliente, POST vacío → aviso y **sin tocar la BD**, solo descripción (31 filas), AND
código+descripción (todas empiezan por `05`), flujos viejos (solo código / solo
serie-lote) intactos, sin coincidencias, y `50%` literal sin traer todo.

### 9.4 Relación con el monorepo `ahintra`

`checkArt/` quedó **excluido de este repo** (`.gitignore` raíz, línea `checkArt/`): es un
repo propio (`github.com/ITAHSECO/checkArt.git`) y los commits se hacen por separado.

```bash
git check-ignore -v checkArt/app.js   # -> .gitignore:8:checkArt/
git -C checkArt status --short        # sus propios cambios
```

---

## 10. Cambios aplicados (2026-11-10) — columna `Existe` + badge

Pedido: *"solo quiero que se notifique con un badge si el articulo existe o no en la tabla
AL0007ARTI"* (antes: `Existe=true` si esta registrado y, si no hay datos en las otras
tablas, devolver 0; `Existe=false` si no esta, devolviendo 0 en todo).

### 10.1 El problema de fondo

`AL0007ARTI` es la **tabla conductora** del `FROM`, asi que un articulo que no esta en el
catalogo **no genera fila** (hoy: "No se encontraron resultados"). Ademas, el filtro
`EXISTENCIA > 0` oculta los articulos registrados sin stock:

| Dato | Valor |
|---|---|
| Articulos en `AL0007ARTI` | 13 046 |
| Aparecen hoy (con stock > 0) | 2 910 |
| **Ocultos** por `EXISTENCIA > 0` | **11 753** (10 116 sin stock alguno) |

### 10.2 Diseño: 3 ramas `UNION ALL` mutuamente excluyentes

| Rama | Cuando entra | `Existe` | Filas |
|---|---|---|---|
| **1** | articulos con `EXISTENCIA > 0` | 1 | **Identica al SP original** (mismo WHERE, mismo volumen, mismo rendimiento) |
| **2** | registrado en `AL0007ARTI` pero **sin stock alguno**, y se busco su **codigo exacto** | 1 | **1 sola fila colapsada** con `EXISTENCIA = 0` (sin desglose de series/almacenes) |
| **3** | **no** registrado en `AL0007ARTI`, codigo buscado sin coincidencia (ni por prefijo en `AR_CCODIGO` ni en `AR_CCODIG2`) | 0 | **1 sola fila** con todo en 0 / vacio |

**Por que la rama 2 es una sola fila**: hay articulos con hasta **1379 series**. Medido
en dev, abrir el desglose hizo pasar `21895-1386` de **353 filas / 15,9 s** a **1379
filas / 82 s**. Con la fila colapsada, `21896-20X` (641 series, sin stock) sale en **1
fila / 97 ms**.

Por **descripcion** no se inventa codigo: si no hay coincidencias sigue saliendo
"No se encontraron resultados" (mismo comportamiento de siempre).

### 10.3 Archivos

| Archivo | Cambio |
|---|---|
| `sql/patch_qinventario_existe.sql` | `ALTER PROCEDURE` con las 3 ramas + columna `Existe` |
| `sql/backup/QINVENTARIO_antes_existe*.sql` | respaldo de la version previa (la que ya tenia `@descripcion`) |
| `app.js` | `'Existe': 'Existe'` **primero** en el `mapa` (columna 1 de la tabla) |
| `views/index.ejs` | badge `<span class="badge bg-success">Existe</span>` / `bg-danger` **No Existe** |

> ⚠️ El alias del SP es `'Existe'` (con mayuscula inicial). En el `mapa` de `app.js` la
> clave debe ser exactamente `'Existe'`: como es un lookup de objeto en JS, `'EXISTE'`
> devuelve `undefined` y la columna se descarta en silencio (fallo encontrado en la
> primera corrida del E2E).

### 10.4 Pruebas

**SP** (`Temp\opencode\test_qinv_existe.js`, transacción + `ROLLBACK`, 18/18):

- `Existe=1` para articulo con stock; misma cantidad de filas que antes en **todos** los
  casos normales (prefijo, descripcion, serie/lote).
- Articulo registrado **sin stock** → 1 fila colapsada con `EXISTENCIA=0` y `Existe=1`.
- Codigo **inexistente** → exactamente 1 fila, `Existe=0`, `CODIGO` = el buscado, todo lo
  demas en 0/vacio.
- Rendimiento: `21895-1386` **353 → 353 filas** (sin cambios), `21896-20X` **0 → 1** en
  97 ms, `302411111` **0 → 1** en 79 ms.
- Compatibilidad: ejecutar sin `@descripcion` (app vieja) sigue funcionando.
- Rollback verificado por sha1.

**E2E** (`Temp\opencode\test_checkart_e2e.js`, app real por HTTP): **16/16**, incluyendo
los 3 badge (verde con stock, verde sin stock + `EXISTENCIA=0`, rojo `No Existe`).

### 10.5 Despliegue

- **dev `192.168.1.100`**: ✅ aplicado y con smoke test OK (sha1 `ed8128b9…`).
- **prod `192.168.1.251`**: ⏳ pendiente → ejecutar `sql/patch_qinventario_existe.sql`
  con respaldo previo, **antes** de desplegar `app.js` / `views/index.ejs`.


