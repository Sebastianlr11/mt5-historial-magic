# 📊 MT5 Historial Magic — Reporte HTML de operaciones por bot

Script para MetaTrader 5 que exporta el historial de operaciones cerradas a un reporte HTML premium, con resumen agregado por Magic Number. Convierte el historial crudo de MT5 en un análisis listo por bot: Win Rate, W/L, break-even y neto de cada estrategia.

---

## ✨ Features

- 📈 **Resumen por bot (Magic Number)** — una fila por estrategia con trades, Win Rate, Avg Win, Avg Loss, W/L, break-even WR y neto
- 🎯 **W/L coloreado por umbral** — verde si ≥ 0.8, rojo si < 0.8 (la métrica que más importa para detectar R:R invertido)
- 🧮 **Break-even WR por bot** — el Win Rate mínimo que cada bot necesita para no perder, calculado automáticamente
- 📋 **Detalle completo de operaciones** — ticket, apertura, SL/TP, cierre, comisión, swap, profit y magic de cada trade
- 📊 **Resumen general** — profit neto, profit factor, win rate, ganadoras/perdedoras, comisiones y swap
- 🎨 **Diseño premium** — tema near-black + cyan, tablas con hover y badges de magic

---

## 🛠️ Stack / Tecnologías

![MQL5](https://img.shields.io/badge/MQL5-Script-00d9ff?style=flat-square&logo=metatrader&logoColor=white)
![MetaTrader 5](https://img.shields.io/badge/MetaTrader_5-compatible-00d9ff?style=flat-square)
![HTML5](https://img.shields.io/badge/HTML5-report-E34F26?style=flat-square&logo=html5&logoColor=white)

---

## 🚀 Cómo usar

1. Copia `ExportHistorialHTML.mq5` a `MQL5\Scripts\`
2. Compila con **F7** en MetaEditor
3. Ejecuta el script desde el panel de Navegador → Scripts en MT5
4. Configura el rango de fechas en la ventana de parámetros
5. El reporte se guarda en `MQL5\Files\` con el nombre indicado

---

## ⚙️ Configuración

| Parámetro | Descripción | Default |
|---|---|---|
| `InpStartDate` | Fecha de inicio del reporte | 2024.01.01 |
| `InpEndDate` | Fecha de fin del reporte | 2024.12.31 |
| `InpFileName` | Nombre del archivo HTML de salida | `Reporte_Magic.html` |

---

## 📐 Arquitectura

```
ExportHistorialHTML.mq5
├── OnStart()              — valida fechas, carga historial, dispara el reporte
├── HistorySelect()        — carga deals del rango
├── Pasada 1               — recopila deals de APERTURA (DEAL_ENTRY_IN)
├── Pasada 2               — empareja CIERRES por DEAL_POSITION_ID
├── BuildBotSummary()      — agrega estadísticas por Magic Number
└── WriteHTMLReport()      — genera el HTML (resumen general + por bot + detalle)
```

**Flujo de datos:**
```
Historial MT5 → empareja apertura/cierre → agrega por magic → HTML
```

---

## 📄 Licencia

[MIT](LICENSE) — Libre para uso personal y comercial.
