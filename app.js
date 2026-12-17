require('dotenv').config();
const express = require('express');
const sql = require('mssql');
const path = require('path');

const app = express();
const PORT = process.env.PORT || 9001;

app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, 'views'));
app.use(express.urlencoded({ extended: true }));
app.use(express.json());

const dbConfig = {
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  server: process.env.DB_SERVER,
  database: process.env.DB_DATABASE,
  port: parseInt(process.env.DB_PORT) || 1433,
  options: {
    encrypt: false,
    trustServerCertificate: true
  }
};

const vacio = (v) => !v || !String(v).trim();

app.get('/', (req, res) => {
  res.render('index', { datos: null, articulo: '', serieLote: '', descripcion: '' });
});

app.post('/consultar', async (req, res) => {
  const { txtArticulo, txtSerieLote, txtDescripcion } = req.body;
  const articulo = String(txtArticulo || '').trim();
  const serieLote = String(txtSerieLote || '').trim();
  const descripcion = String(txtDescripcion || '').trim();

  // Criterio minimo: sin nada, QINVENTARIO tendria que escanear los 13k articulos.
  if (vacio(articulo) && vacio(serieLote) && vacio(descripcion)) {
    return res.render('index', {
      datos: null, articulo, serieLote, descripcion,
      error: 'Ingrese al menos un criterio: codigo, serie/lote o descripcion.'
    });
  }

  try {
    console.log('Parametros recibidos:', { criterio: articulo, serie_lote: serieLote, descripcion });
    const pool = await sql.connect(dbConfig);
    console.log('Conectado a SQL Server');
    const result = await pool.request()
      .input('criterio', sql.VarChar, articulo)
      .input('serie_lote', sql.VarChar, serieLote)
      .input('descripcion', sql.VarChar, descripcion)   // NUEVO: 3er parametro del SP
      .execute('QINVENTARIO');
    console.log('Filas devueltas:', result.recordset.length);
    const mapa = {
      'Existe': 'Existe',
      'ALMACEN': 'Almacen',
      'MARCA': 'Marca',
      'CATEGORIA': 'Categoria',
      'CODIGO': 'Codigo',
      'COD.FAB': 'Cod_Fab',
      'EXISTENCIA': 'Existencia',
      'ARTICULO': 'Descripcion',
      'SERIE_LOTE': 'Serie_lote',
      'VENCIDO': 'Vencido'
    };
    const datos = result.recordset.map(row => {
      const filtered = {};
      Object.keys(mapa).forEach(col => {
        if (row[col] !== undefined) filtered[mapa[col]] = row[col];
      });
      return filtered;
    });
    console.log('Datos filtrados:', datos.length ? JSON.stringify(datos[0]) : '(sin filas)');
    res.render('index', { datos, articulo, serieLote, descripcion });
  } catch (err) {
    console.error('Error al consultar:', err);
    res.render('index', { datos: [], articulo, serieLote, descripcion, error: err.message });
  }
});

app.listen(PORT, () => {
  console.log(`Servidor corriendo en http://localhost:${PORT}`);
});
