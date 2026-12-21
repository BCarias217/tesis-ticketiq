// ============================================================================
// services/reportesGeneradores.js — Convierte un "reporte" en un archivo
// Excel (.xlsx) o PDF.
//
// La idea clave de este archivo es SEPARAR dos responsabilidades:
//   1) QUÉ datos tiene un reporte (eso lo arma services/reportes.js con
//      consultas SQL).
//   2) CÓMO se dibuja ese reporte en un archivo (eso se hace aquí).
//
// Para lograrlo, todos los reportes tienen la MISMA forma (un objeto):
//
//   {
//     titulo: 'Listado de tickets',
//     subtitulo: 'Empresa X · del 01/10/2026 al 27/10/2026',
//     resumen: [['Total de tickets', 15], ['Resueltos', 9]],   // opcional
//     secciones: [
//       {
//         titulo: 'Tickets',
//         columnas: [{ titulo: '#', clave: 'id', ancho: 8 }, ...],
//         filas: [{ id: 15, titulo: '...' }, ...],
//       },
//     ],
//   }
//
// Así, con UNA sola función para Excel y UNA para PDF se dibujan los seis
// reportes. Si mañana agregas un reporte nuevo, solo armas ese objeto y
// estas funciones lo dibujan sin cambiar nada aquí.
//
// Librerías (se instalan con: npm install exceljs pdfkit):
//   * exceljs: crea archivos Excel reales, con formato, filtros, etc.
//   * pdfkit:  dibuja PDFs "a mano": texto, rectángulos e imágenes.
// ============================================================================

const fs = require('fs');
const path = require('path');
const ExcelJS = require('exceljs');
const PDFDocument = require('pdfkit');

const NARANJA = 'FE962C';
const GRIS_OSCURO = '515E66';
const RUTA_LOGO = path.join(__dirname, '..', 'assets', 'logo.png');

/** Convierte cualquier valor de celda a texto para mostrarlo. */
function aTexto(valor) {
  if (valor === null || valor === undefined) return '';
  if (valor instanceof Date) {
    const d = (n) => String(n).padStart(2, '0');
    return `${d(valor.getDate())}/${d(valor.getMonth() + 1)}/${valor.getFullYear()} ${d(valor.getHours())}:${d(valor.getMinutes())}`;
  }
  return String(valor);
}

// ---------------------------------------------------------------------------
// EXCEL
// ---------------------------------------------------------------------------

/**
 * Genera el Excel y devuelve un Buffer (los bytes del archivo en memoria),
 * listo para mandarlo al navegador con res.send().
 * Cada sección del reporte va en su propia hoja (pestaña) del libro.
 */
async function generarExcel(reporte) {
  const libro = new ExcelJS.Workbook();
  libro.creator = 'TicketIQ';
  libro.created = new Date();

  // Hoja "Resumen" solo si el reporte trae indicadores generales.
  if (reporte.resumen && reporte.resumen.length > 0) {
    const hoja = libro.addWorksheet('Resumen');
    hoja.columns = [{ width: 42 }, { width: 22 }];
    hoja.addRow([reporte.titulo]).font = { bold: true, size: 16, color: { argb: 'FF' + GRIS_OSCURO } };
    hoja.addRow([reporte.subtitulo]).font = { italic: true, color: { argb: 'FF7F8C8D' } };
    hoja.addRow([]);
    for (const [etiqueta, valor] of reporte.resumen) {
      const fila = hoja.addRow([etiqueta, valor]);
      fila.getCell(1).font = { bold: true };
    }
  }

  reporte.secciones.forEach((seccion, indice) => {
    // Excel limita los nombres de hoja a 31 caracteres y prohíbe : \ / ? * [ ]
    const nombreHoja = (seccion.titulo || `Hoja ${indice + 1}`).replace(/[:\\/?*[\]]/g, ' ').slice(0, 31);
    const hoja = libro.addWorksheet(nombreHoja, {
      views: [{ state: 'frozen', ySplit: 3 }], // deja fijas las filas de título y encabezado al bajar
    });

    hoja.columns = seccion.columnas.map((c) => ({ width: Math.max(10, (c.ancho || 14) * 1.2) }));

    // Fila 1: título del reporte. Fila 2: subtítulo.
    hoja.mergeCells(1, 1, 1, seccion.columnas.length);
    hoja.getCell(1, 1).value = `${reporte.titulo} — ${seccion.titulo}`;
    hoja.getCell(1, 1).font = { bold: true, size: 14, color: { argb: 'FF' + GRIS_OSCURO } };
    hoja.mergeCells(2, 1, 2, seccion.columnas.length);
    hoja.getCell(2, 1).value = reporte.subtitulo;
    hoja.getCell(2, 1).font = { italic: true, color: { argb: 'FF7F8C8D' } };

    // Fila 3: encabezados con fondo naranja.
    const encabezado = hoja.getRow(3);
    seccion.columnas.forEach((c, i) => {
      const celda = encabezado.getCell(i + 1);
      celda.value = c.titulo;
      celda.font = { bold: true, color: { argb: 'FFFFFFFF' } };
      celda.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF' + NARANJA } };
      celda.alignment = { vertical: 'middle', wrapText: true };
    });
    encabezado.height = 22;

    // Datos. Las fechas se guardan como fecha REAL de Excel (no texto),
    // así el usuario puede ordenar o filtrar por fecha dentro de Excel.
    seccion.filas.forEach((fila, i) => {
      const valores = seccion.columnas.map((c) => {
        const v = fila[c.clave];
        if (v === null || v === undefined) return '';
        // Excel no guarda zona horaria: exceljs escribe la fecha en UTC y
        // en Honduras se vería 6 horas adelantada. Se "corre" la fecha
        // para que Excel muestre la misma hora local que ve el usuario.
        if (v instanceof Date) return new Date(v.getTime() - v.getTimezoneOffset() * 60000);
        return v;
      });
      const r = hoja.addRow(valores);
      seccion.columnas.forEach((c, j) => {
        if (fila[c.clave] instanceof Date) r.getCell(j + 1).numFmt = 'dd/mm/yyyy hh:mm';
      });
      if (i % 2 === 1) {
        r.eachCell({ includeEmpty: true }, (celda) => {
          celda.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF5F6F6' } };
        });
      }
    });

    if (seccion.filas.length === 0) {
      hoja.addRow(['Sin datos para el periodo seleccionado']).font = { italic: true };
    } else {
      // Autofiltro: pone las flechitas de filtro en cada encabezado.
      hoja.autoFilter = { from: { row: 3, column: 1 }, to: { row: 3, column: seccion.columnas.length } };
    }
  });

  return Buffer.from(await libro.xlsx.writeBuffer());
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

/**
 * Genera el PDF y devuelve un Buffer. PDFKit no tiene "tablas"
 * automáticas: se dibujan a mano, calculando el alto de cada fila según
 * el texto más largo y saltando de página cuando ya no cabe.
 */
function generarPdf(reporte) {
  return new Promise((resolve, reject) => {
    // Hoja A4 horizontal (landscape): cabe más columnas a lo ancho.
    const doc = new PDFDocument({ size: 'A4', layout: 'landscape', margin: 36, bufferPages: true });
    const partes = [];
    doc.on('data', (p) => partes.push(p));
    doc.on('end', () => resolve(Buffer.concat(partes)));
    doc.on('error', reject);

    const izquierda = doc.page.margins.left;
    const anchoUtil = doc.page.width - doc.page.margins.left - doc.page.margins.right;
    const limiteInferior = () => doc.page.height - doc.page.margins.bottom - 20;

    // ----- Encabezado del documento -----
    if (fs.existsSync(RUTA_LOGO)) {
      try {
        doc.image(RUTA_LOGO, izquierda, 28, { height: 34 });
      } catch (_) {
        // Si el logo no se puede leer, el reporte sale igual sin él.
      }
    }
    doc.fillColor('#' + GRIS_OSCURO).font('Helvetica-Bold').fontSize(18)
      .text(reporte.titulo, izquierda, 30, { width: anchoUtil, align: 'right' });
    doc.font('Helvetica').fontSize(10).fillColor('#7F8C8D')
      .text(reporte.subtitulo, izquierda, doc.y + 2, { width: anchoUtil, align: 'right' });
    doc.moveTo(izquierda, 72).lineTo(izquierda + anchoUtil, 72).lineWidth(2).strokeColor('#' + NARANJA).stroke();
    doc.y = 84;

    // ----- Tarjetas de resumen (indicadores) -----
    if (reporte.resumen && reporte.resumen.length > 0) {
      const porFila = 4;
      const anchoTarjeta = (anchoUtil - (porFila - 1) * 10) / porFila;
      const altoTarjeta = 44;
      reporte.resumen.forEach(([etiqueta, valor], i) => {
        const col = i % porFila;
        if (col === 0 && i > 0) doc.y += altoTarjeta + 8;
        if (col === 0 && doc.y + altoTarjeta > limiteInferior()) doc.addPage();
        const x = izquierda + col * (anchoTarjeta + 10);
        const y = doc.y;
        doc.roundedRect(x, y, anchoTarjeta, altoTarjeta, 6).fillAndStroke('#FFF4E8', '#' + NARANJA);
        doc.fillColor('#7F8C8D').font('Helvetica').fontSize(8.5).text(etiqueta, x + 8, y + 7, { width: anchoTarjeta - 16 });
        doc.fillColor('#' + GRIS_OSCURO).font('Helvetica-Bold').fontSize(14).text(aTexto(valor), x + 8, y + 21, { width: anchoTarjeta - 16 });
        doc.y = y;
      });
      doc.y += altoTarjeta + 16;
    }

    // ----- Secciones (tablas) -----
    for (const seccion of reporte.secciones) {
      const totalAncho = seccion.columnas.reduce((s, c) => s + (c.ancho || 14), 0);
      const anchos = seccion.columnas.map((c) => ((c.ancho || 14) / totalAncho) * anchoUtil);
      const relleno = 4;
      const tamLetra = 8.5;

      const altoFila = (textos, fuente) => {
        doc.font(fuente).fontSize(tamLetra);
        let max = 0;
        textos.forEach((t, i) => {
          max = Math.max(max, doc.heightOfString(t, { width: anchos[i] - relleno * 2 }));
        });
        return max + relleno * 2;
      };

      const dibujarFila = (textos, y, { fondo, colorTexto, fuente }) => {
        const alto = altoFila(textos, fuente);
        if (fondo) doc.rect(izquierda, y, anchoUtil, alto).fill(fondo);
        let x = izquierda;
        doc.font(fuente).fontSize(tamLetra).fillColor(colorTexto);
        textos.forEach((t, i) => {
          doc.text(t, x + relleno, y + relleno, { width: anchos[i] - relleno * 2 });
          x += anchos[i];
        });
        return alto;
      };

      const titulos = seccion.columnas.map((c) => c.titulo);
      const dibujarEncabezado = () => {
        // Se guarda "y" ANTES de dibujar: doc.text() mueve doc.y por su
        // cuenta, así que sumar el alto a doc.y después contaría doble.
        const y = doc.y;
        const alto = dibujarFila(titulos, y, { fondo: '#' + NARANJA, colorTexto: '#FFFFFF', fuente: 'Helvetica-Bold' });
        doc.y = y + alto;
      };

      // Título de la sección (si no cabe con al menos una fila, nueva página).
      if (doc.y + 60 > limiteInferior()) doc.addPage();
      doc.fillColor('#' + GRIS_OSCURO).font('Helvetica-Bold').fontSize(12).text(seccion.titulo, izquierda, doc.y);
      doc.y += 4;
      dibujarEncabezado();

      if (seccion.filas.length === 0) {
        doc.fillColor('#7F8C8D').font('Helvetica-Oblique').fontSize(9)
          .text('Sin datos para el periodo seleccionado', izquierda + relleno, doc.y + relleno);
        doc.y += 20;
      }

      seccion.filas.forEach((fila, i) => {
        const textos = seccion.columnas.map((c) => aTexto(fila[c.clave]));
        const alto = altoFila(textos, 'Helvetica');
        // ¿Ya no cabe esta fila? Nueva página y se repite el encabezado.
        if (doc.y + alto > limiteInferior()) {
          doc.addPage();
          doc.y = doc.page.margins.top;
          dibujarEncabezado();
        }
        const y = doc.y;
        dibujarFila(textos, y, { fondo: i % 2 === 1 ? '#F5F6F6' : null, colorTexto: '#2C3539', fuente: 'Helvetica' });
        doc.y = y + alto;
      });
      doc.y += 18;
    }

    // ----- Pie de página: "Página X de Y" en todas las páginas -----
    // bufferPages: true (arriba) permite volver a cada página al final,
    // cuando ya se sabe cuántas páginas hay en total.
    const rango = doc.bufferedPageRange();
    for (let i = rango.start; i < rango.start + rango.count; i++) {
      doc.switchToPage(i);
      // Se quita el margen inferior un momento: si no, PDFKit cree que el
      // texto del pie "no cabe" y crea una página nueva en blanco.
      const margenInferior = doc.page.margins.bottom;
      doc.page.margins.bottom = 0;
      const yPie = doc.page.height - margenInferior + 6;
      doc.font('Helvetica').fontSize(8).fillColor('#7F8C8D');
      doc.text(`Generado por TicketIQ el ${aTexto(new Date())}`, izquierda, yPie, { width: anchoUtil / 2, lineBreak: false });
      doc.text(`Página ${i + 1} de ${rango.count}`, izquierda + anchoUtil / 2, yPie, { width: anchoUtil / 2, align: 'right', lineBreak: false });
      doc.page.margins.bottom = margenInferior;
    }

    doc.end();
  });
}

module.exports = { generarExcel, generarPdf };
