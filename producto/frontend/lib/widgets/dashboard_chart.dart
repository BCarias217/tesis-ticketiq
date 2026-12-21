// ============================================================================
// widgets/dashboard_chart.dart — Dibuja una gráfica real (pastel, barra o
// línea) a partir de una lista de { etiqueta, valor }.
//
// Se usa en dos lugares: en el propio Dashboard (categoría/prioridad, con
// colores fijos para cada valor conocido) y dentro del panel de "pídele un
// dashboard a la IA" (donde las etiquetas pueden ser cualquier cosa —
// nombres de técnicos, fechas — así que ahí se usa una paleta genérica que
// rota por color).
// ============================================================================

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../services/dashboard_service.dart';
import '../utils/brand_colors.dart';

class DashboardChart extends StatelessWidget {
  final String tipo; // 'pastel' | 'barra' | 'linea'
  final List<GraficaDato> datos;
  final Map<String, Color>? colores;

  const DashboardChart({super.key, required this.tipo, required this.datos, this.colores});

  static const List<Color> _paleta = [
    BrandColors.orange,
    BrandColors.slateDark,
    Colors.green,
    Colors.blueAccent,
    Colors.purple,
    Colors.amber,
    Colors.teal,
    Colors.pinkAccent,
  ];

  Color _colorPara(int indice, String etiqueta) {
    final fijo = colores?[etiqueta];
    if (fijo != null) return fijo;
    return _paleta[indice % _paleta.length];
  }

  String _etiquetaCorta(String etiqueta) {
    return etiqueta.length > 10 ? '${etiqueta.substring(0, 9)}…' : etiqueta;
  }

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Text('Sin datos todavía', style: TextStyle(fontSize: 12, color: Colors.grey.shade500))),
      );
    }

    switch (tipo) {
      case 'pastel':
        return _construirPastel();
      case 'linea':
        return _construirLinea();
      case 'barra':
      default:
        return _construirBarra();
    }
  }

  Widget _ejeInferior(double value, TitleMeta meta) {
    final indice = value.toInt();
    if (indice < 0 || indice >= datos.length) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(_etiquetaCorta(datos[indice].etiqueta), style: const TextStyle(fontSize: 9.5)),
    );
  }

  Widget _construirPastel() {
    final total = datos.fold<int>(0, (acumulado, d) => acumulado + d.valor);
    return SizedBox(
      height: 220,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: 36,
                sections: [
                  for (var i = 0; i < datos.length; i++)
                    PieChartSectionData(
                      value: datos[i].valor.toDouble(),
                      color: _colorPara(i, datos[i].etiqueta),
                      title: total == 0 ? '' : '${((datos[i].valor / total) * 100).round()}%',
                      radius: 60,
                      titleStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: ListView.builder(
              itemCount: datos.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: _colorPara(i, datos[i].etiqueta), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(datos[i].etiqueta, style: const TextStyle(fontSize: 11.5), overflow: TextOverflow.ellipsis),
                    ),
                    Text('${datos[i].valor}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // El bug de "7." y "2" partidos en dos líneas pasaba por esto: maxY se
  // calculaba como "techoBase * 1.2", que casi siempre da un número con
  // decimales (6 * 1.2 = 7.2). fl_chart usa maxY para DECIDIR SOLO, de
  // forma automática, cada cuánto poner una marca en el eje izquierdo —
  // y como nunca le dijimos qué texto dibujar en cada marca, dibujaba el
  // número tal cual salía de su cálculo interno (con decimales), y ese
  // texto no cabía en los 28px reservados, así que el navegador lo
  // partía en dos líneas ("7." arriba, "2" abajo — en realidad era "7.2").
  //
  // Esta función es el reemplazo del texto que fl_chart dibuja en cada
  // marca del eje izquierdo (se la vamos a pasar como getTitlesWidget más
  // abajo): en vez de dejar que fl_chart decida el texto, se lo damos ya
  // redondeado a un número entero, y si por alguna razón llegara un valor
  // que no es exactamente entero, simplemente no se dibuja nada en esa
  // marca en vez de mostrar un decimal feo.
  Widget _ejeIzquierdo(double value, TitleMeta meta) {
    if (value != value.roundToDouble()) return const SizedBox.shrink();
    return Text(value.round().toString(), style: const TextStyle(fontSize: 10.5));
  }

  Widget _construirBarra() {
    final maxValor = datos.map((d) => d.valor).fold<int>(0, (a, b) => a > b ? a : b);
    final techoBase = maxValor == 0 ? 1 : maxValor;
    // ceilToDouble() redondea siempre HACIA ARRIBA al entero más cercano
    // (7.2 → 8.0), así maxY queda entero y las marcas automáticas de
    // fl_chart ya no heredan decimales de él.
    final techo = (techoBase * 1.2).ceilToDouble();
    // Fijamos nosotros el intervalo entre marcas (en vez de dejar que
    // fl_chart lo calcule solo): lo partimos en 4 marcas parejas,
    // redondeadas hacia arriba para que también sean siempre enteras, con
    // un mínimo de 1 para no dividir entre 0 cuando el techo es chico.
    final intervaloCalculado = (techo / 4).ceilToDouble();
    final intervalo = intervaloCalculado < 1 ? 1.0 : intervaloCalculado;

    return SizedBox(
      height: 220,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: techo,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: intervalo,
                getTitlesWidget: _ejeIzquierdo,
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(showTitles: true, reservedSize: 40, getTitlesWidget: _ejeInferior),
            ),
          ),
          barGroups: [
            for (var i = 0; i < datos.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: datos[i].valor.toDouble(),
                    color: _colorPara(i, datos[i].etiqueta),
                    width: 18,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _construirLinea() {
    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(showTitles: true, reservedSize: 40, getTitlesWidget: _ejeInferior),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < datos.length; i++) FlSpot(i.toDouble(), datos[i].valor.toDouble())],
              isCurved: true,
              color: BrandColors.orange,
              barWidth: 3,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(show: true, color: BrandColors.orange.withValues(alpha: 0.15)),
            ),
          ],
        ),
      ),
    );
  }
}
