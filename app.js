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

app.get('/', (req, res) => {
  res.render('index', { datos: null, articulo: '', serieLote: '' });
});

app.post('/consultar', async (req, res) => {
  const { txtArticulo, txtSerieLote } = req.body;
  try {
    console.log('Parametros recibidos:', { criterio: txtArticulo, serie_lote: txtSerieLote });
    const pool = await sql.connect(dbConfig);
    console.log('Conectado a SQL Server');
    const result = await pool.request()
      .input('criterio', sql.VarChar, txtArticulo || '')
      .input('serie_lote', sql.VarChar, txtSerieLote || '')
      .execute('QINVENTARIO');
    console.log('Filas devueltas:', result.recordset.length);
    const mapa = {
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
    console.log('Datos filtrados:', JSON.stringify(datos[0]));
    res.render('index', { datos, articulo: txtArticulo || '', serieLote: txtSerieLote || '' });
  } catch (err) {
    console.error('Error al consultar:', err);
    res.render('index', { datos: [], articulo: txtArticulo || '', serieLote: txtSerieLote || '', error: err.message });
  }
});

app.listen(PORT, () => {
  console.log(`Servidor corriendo en http://localhost:${PORT}`);
});
