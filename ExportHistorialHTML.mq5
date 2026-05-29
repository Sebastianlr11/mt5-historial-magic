//+------------------------------------------------------------------+
//|                                    ReporteHistorialMagic.mq5     |
//|                                                                    |
//|  Genera un reporte HTML del historial de operaciones cerradas    |
//|  incluyendo la columna de Magic Number por cada transaccion y    |
//|  una tabla resumen por bot (agregada por Magic Number).          |
//|                                                                    |
//|  INSTRUCCIONES DE USO:                                           |
//|    1. Copiar este archivo a: MQL5\Scripts\                       |
//|    2. Compilar en MetaEditor (F7)                                |
//|    3. Ejecutar desde el panel de Scripts en MT5                  |
//|    4. El reporte HTML se guarda en: MQL5\Files\                  |
//|                                                                    |
//|  LOGICA DE DATOS:                                                |
//|    - Se usa HistorySelect() para cargar el historial             |
//|    - Se filtran solo deals BUY/SELL (no balances ni creditos)    |
//|    - Los deals de APERTURA se emparejan con los de CIERRE        |
//|      usando DEAL_POSITION_ID como clave de enlace                |
//|    - Se extrae DEAL_MAGIC de cada deal                           |
//+------------------------------------------------------------------+
#property copyright   "Reports_MT5"
#property version     "2.00"
#property description "Reporte HTML del historial con Magic Number + resumen por bot"
#property script_show_inputs

//+------------------------------------------------------------------+
//| PARAMETROS DE ENTRADA                                            |
//+------------------------------------------------------------------+
input datetime InpStartDate = D'2024.01.01 00:00'; // Fecha de inicio del reporte
input datetime InpEndDate   = D'2024.12.31 23:59'; // Fecha de fin del reporte
input string   InpFileName  = "Reporte_Magic.html"; // Nombre del archivo de salida

//+------------------------------------------------------------------+
//| Estructura para almacenar los datos de una operacion cerrada     |
//+------------------------------------------------------------------+
struct STrade
  {
   ulong             posTicket;    // ID de la posicion (ticket visible al usuario)
   ulong             openDeal;     // Ticket del deal de apertura
   datetime          openTime;     // Fecha/hora de apertura
   string            type;         // "Buy" o "Sell"
   double            volume;       // Volumen en lotes
   string            symbol;       // Simbolo del instrumento
   double            openPrice;    // Precio de apertura
   double            sl;           // Stop Loss al momento de apertura
   double            tp;           // Take Profit al momento de apertura
   datetime          closeTime;    // Fecha/hora de cierre
   double            closePrice;   // Precio de cierre
   double            commission;   // Comision total (apertura + cierre si aplica)
   double            swap;         // Swap acumulado de la posicion
   double            profit;       // Ganancia o perdida neta en divisa de cuenta
   long              magic;        // Magic Number (0 = operacion manual)
  };

//+------------------------------------------------------------------+
//| Estructura para el resumen agregado por bot (Magic Number)       |
//+------------------------------------------------------------------+
struct SBot
  {
   long              magic;        // Magic Number del bot (0 = Manual)
   string            symbol;       // Simbolo de referencia (primer trade del bot)
   int               trades;       // Numero de operaciones
   int               wins;         // Operaciones ganadoras
   int               losses;       // Operaciones perdedoras
   double            net;          // Profit neto acumulado (columna profit)
   double            winSum;       // Suma de ganancias (para AvgWin)
   double            lossSum;      // Suma de perdidas en valor absoluto (para AvgLoss)
  };

//+------------------------------------------------------------------+
//| FUNCION PRINCIPAL DEL SCRIPT                                     |
//+------------------------------------------------------------------+
void OnStart()
  {
//--- Validar que el rango de fechas sea coherente
   if(InpStartDate >= InpEndDate)
     {
      Print("ERROR: La fecha de inicio debe ser anterior a la fecha de fin.");
      return;
     }

   string fileName = InpFileName;
   StringTrimLeft(fileName);
   StringTrimRight(fileName);
   if(StringLen(fileName) == 0)
     {
      Print("ERROR: El nombre del archivo no puede estar vacio.");
      return;
     }

//--- Cargar el historial de deals en el rango de fechas indicado
   if(!HistorySelect(InpStartDate, InpEndDate))
     {
      Print("ERROR: No se pudo cargar el historial. Codigo: ", GetLastError());
      return;
     }

   int totalDeals = HistoryDealsTotal();
   Print("--- Inicio de procesamiento ---");
   Print("Deals encontrados en el rango: ", totalDeals);

   if(totalDeals == 0)
     {
      Print("No hay deals en el rango de fechas especificado.");
      return;
     }

//--- Arrays para indexar los deals de APERTURA por DEAL_POSITION_ID
   long   posIds[];       // IDs de posicion de los deals de entrada
   STrade entryTrades[];  // Datos de los deals de entrada
   int    entryCount = 0;

//--- Array final con operaciones completas (apertura + cierre emparejados)
   STrade closedTrades[];
   int    closedCount = 0;

//===================================================================
//  PASADA 1: Recopilar todos los deals de APERTURA (DEAL_ENTRY_IN)
//  Se guardan en un mapa provisional indexado por positionId
//===================================================================
   for(int i = 0; i < totalDeals; i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;

      //--- Filtrar: solo operaciones de mercado (BUY/SELL)
      //    Esto descarta: balance, credito, correcciones, dividendos, etc.
      ENUM_DEAL_TYPE dealType = (ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket, DEAL_TYPE);
      if(dealType != DEAL_TYPE_BUY && dealType != DEAL_TYPE_SELL)
         continue;

      //--- Filtrar: solo deals que ABREN una posicion
      ENUM_DEAL_ENTRY dealEntry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(dealEntry != DEAL_ENTRY_IN)
         continue;

      //--- Obtener el ID de posicion para poder emparejarlo con el cierre
      long posId = HistoryDealGetInteger(ticket, DEAL_POSITION_ID);

      //--- Guardar datos del deal de apertura
      ArrayResize(posIds, entryCount + 1);
      ArrayResize(entryTrades, entryCount + 1);

      posIds[entryCount]                 = posId;
      entryTrades[entryCount].posTicket  = (ulong)posId;
      entryTrades[entryCount].openDeal   = ticket;
      entryTrades[entryCount].openTime   = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
      entryTrades[entryCount].type       = (dealType == DEAL_TYPE_BUY) ? "Buy" : "Sell";
      entryTrades[entryCount].volume     = HistoryDealGetDouble(ticket, DEAL_VOLUME);
      entryTrades[entryCount].symbol     = HistoryDealGetString(ticket, DEAL_SYMBOL);
      entryTrades[entryCount].openPrice  = HistoryDealGetDouble(ticket, DEAL_PRICE);
      entryTrades[entryCount].sl         = HistoryDealGetDouble(ticket, DEAL_SL);
      entryTrades[entryCount].tp         = HistoryDealGetDouble(ticket, DEAL_TP);
      entryTrades[entryCount].commission = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      entryTrades[entryCount].magic      = HistoryDealGetInteger(ticket, DEAL_MAGIC);

      //--- Inicializar campos de cierre (se completan en la Pasada 2)
      entryTrades[entryCount].closeTime  = 0;
      entryTrades[entryCount].closePrice = 0;
      entryTrades[entryCount].swap       = 0;
      entryTrades[entryCount].profit     = 0;

      entryCount++;
     }

//===================================================================
//  PASADA 2: Recopilar deals de CIERRE (DEAL_ENTRY_OUT / INOUT)
//  y construir la operacion completa emparejando con la apertura
//===================================================================
   for(int i = 0; i < totalDeals; i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;

      //--- Solo operaciones de mercado
      ENUM_DEAL_TYPE dealType = (ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket, DEAL_TYPE);
      if(dealType != DEAL_TYPE_BUY && dealType != DEAL_TYPE_SELL)
         continue;

      //--- Solo deals que CIERRAN una posicion (OUT) o que invierten (INOUT)
      //    DEAL_ENTRY_INOUT ocurre cuando se cierra y se abre en sentido contrario
      ENUM_DEAL_ENTRY dealEntry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(dealEntry != DEAL_ENTRY_OUT && dealEntry != DEAL_ENTRY_INOUT)
         continue;

      long posId = HistoryDealGetInteger(ticket, DEAL_POSITION_ID);

      //--- Buscar el deal de apertura correspondiente por positionId
      int matchIdx = -1;
      for(int j = 0; j < entryCount; j++)
        {
         if(posIds[j] == posId)
           {
            matchIdx = j;
            break;
           }
        }

      //--- Expandir el array de trades cerrados
      ArrayResize(closedTrades, closedCount + 1);

      if(matchIdx >= 0)
        {
         //--- Apertura encontrada: copiar todos los datos del deal de entrada
         closedTrades[closedCount] = entryTrades[matchIdx];
        }
      else
        {
         //--- Apertura fuera del rango seleccionado o no encontrada.
         //    Se rellenan los campos disponibles con los datos del cierre.
         closedTrades[closedCount].posTicket  = (ulong)posId;
         closedTrades[closedCount].openDeal   = 0;
         closedTrades[closedCount].openTime   = 0;
         closedTrades[closedCount].type       = (dealType == DEAL_TYPE_BUY) ? "Buy" : "Sell";
         closedTrades[closedCount].volume     = HistoryDealGetDouble(ticket, DEAL_VOLUME);
         closedTrades[closedCount].symbol     = HistoryDealGetString(ticket, DEAL_SYMBOL);
         closedTrades[closedCount].openPrice  = 0;
         closedTrades[closedCount].sl         = 0;
         closedTrades[closedCount].tp         = 0;
         closedTrades[closedCount].commission = 0;
         closedTrades[closedCount].magic      = HistoryDealGetInteger(ticket, DEAL_MAGIC);
        }

      //--- Completar con los datos del CIERRE
      closedTrades[closedCount].closeTime   = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
      closedTrades[closedCount].closePrice  = HistoryDealGetDouble(ticket, DEAL_PRICE);
      closedTrades[closedCount].swap        = HistoryDealGetDouble(ticket, DEAL_SWAP);
      closedTrades[closedCount].profit      = HistoryDealGetDouble(ticket, DEAL_PROFIT);

      //--- Sumar la comision del deal de cierre (algunos brokers la cobran en ambos lados)
      closedTrades[closedCount].commission += HistoryDealGetDouble(ticket, DEAL_COMMISSION);

      closedCount++;
     }

//--- Verificar que se encontraron operaciones
   if(closedCount == 0)
     {
      Print("No se encontraron operaciones cerradas en el rango especificado.");
      Print("Verifica que las fechas cubran el historial cargado en MT5.");
      return;
     }

   Print("Operaciones cerradas procesadas: ", closedCount);

//--- Generar el archivo HTML con el reporte completo
   WriteHTMLReport(closedTrades, closedCount);
  }

//+------------------------------------------------------------------+
//| Retorna un precio formateado o un guion si el valor es cero      |
//+------------------------------------------------------------------+
string PriceToStr(double value, int digits)
  {
   if(value == 0.0)
      return "&mdash;";
   return DoubleToString(value, digits);
  }

//+------------------------------------------------------------------+
//| Retorna una fecha/hora formateada o un guion si es cero          |
//+------------------------------------------------------------------+
string DateToStr(datetime dt)
  {
   if(dt == 0)
      return "&mdash;";
   return TimeToString(dt, TIME_DATE | TIME_SECONDS);
  }

//+------------------------------------------------------------------+
//| Retorna la clase CSS de profit segun el valor sea +/- o cero     |
//+------------------------------------------------------------------+
string ProfitCSS(double value)
  {
   if(value > 0.0)  return "profit-pos";
   if(value < 0.0)  return "profit-neg";
   return "profit-zero";
  }

//+------------------------------------------------------------------+
//| Construye el resumen agregado por bot (Magic) y lo ordena por    |
//| profit neto descendente. Devuelve el numero de bots distintos.   |
//+------------------------------------------------------------------+
int BuildBotSummary(STrade &trades[], int count, SBot &bots[])
  {
   int botCount = 0;

   for(int i = 0; i < count; i++)
     {
      long m = trades[i].magic;

      //--- Buscar si el bot ya existe en el resumen
      int idx = -1;
      for(int k = 0; k < botCount; k++)
        {
         if(bots[k].magic == m)
           {
            idx = k;
            break;
           }
        }

      //--- Si no existe, crearlo
      if(idx < 0)
        {
         ArrayResize(bots, botCount + 1);
         bots[botCount].magic   = m;
         bots[botCount].symbol  = trades[i].symbol;
         bots[botCount].trades  = 0;
         bots[botCount].wins    = 0;
         bots[botCount].losses  = 0;
         bots[botCount].net     = 0.0;
         bots[botCount].winSum  = 0.0;
         bots[botCount].lossSum = 0.0;
         idx = botCount;
         botCount++;
        }

      //--- Acumular estadisticas
      double p = trades[i].profit;
      bots[idx].trades++;
      bots[idx].net += p;
      if(p > 0.0)
        {
         bots[idx].wins++;
         bots[idx].winSum += p;
        }
      else if(p < 0.0)
        {
         bots[idx].losses++;
         bots[idx].lossSum += (-p);
        }
     }

//--- Ordenar por profit neto descendente (bubble sort sobre SBot)
   for(int a = 0; a < botCount - 1; a++)
      for(int b = 0; b < botCount - 1 - a; b++)
         if(bots[b].net < bots[b + 1].net)
           {
            SBot tmp   = bots[b];
            bots[b]    = bots[b + 1];
            bots[b + 1] = tmp;
           }

   return botCount;
  }

//+------------------------------------------------------------------+
//| Genera y escribe el reporte HTML completo en MQL5\Files\         |
//+------------------------------------------------------------------+
void WriteHTMLReport(STrade &trades[], int count)
  {
//--- Calcular totales y estadisticas del conjunto de operaciones
   double totalProfit = 0.0;
   double totalComm   = 0.0;
   double totalSwap   = 0.0;
   int    countWin    = 0;
   int    countLoss   = 0;
   int    countBE     = 0;   // Break-even (profit exactamente cero)
   double grossWin    = 0.0; // Suma de ganancias (para AvgWin global y PF)
   double grossLoss   = 0.0; // Suma de perdidas en valor absoluto

   for(int i = 0; i < count; i++)
     {
      totalProfit += trades[i].profit;
      totalComm   += trades[i].commission;
      totalSwap   += trades[i].swap;
      if(trades[i].profit > 0.0)      { countWin++;  grossWin  += trades[i].profit; }
      else if(trades[i].profit < 0.0) { countLoss++; grossLoss += (-trades[i].profit); }
      else                            { countBE++; }
     }

   double winRate = (count > 0) ? ((double)countWin / count) * 100.0 : 0.0;
   double profitFactor = (grossLoss > 0.0) ? (grossWin / grossLoss) : 0.0;
   string currency = AccountInfoString(ACCOUNT_CURRENCY);

//--- Construir el resumen por bot (agregado por Magic)
   SBot bots[];
   int botCount = BuildBotSummary(trades, count, bots);

//--- Abrir el archivo para escritura (crea o sobreescribe si existe)
   int handle = FileOpen(InpFileName, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(handle == INVALID_HANDLE)
     {
      Print("ERROR: No se pudo crear el archivo '", InpFileName, "'.");
      Print("Codigo de error: ", GetLastError());
      Print("Verifica permisos de escritura en MQL5\\Files\\");
      return;
     }

//=======================================================================
//  HTML: DOCTYPE, HEAD y ESTILOS CSS (tema premium near-black + cyan)
//=======================================================================
   FileWriteString(handle, "<!DOCTYPE html>\n");
   FileWriteString(handle, "<html lang=\"es\">\n");
   FileWriteString(handle, "<head>\n");
   FileWriteString(handle, "  <meta charset=\"windows-1252\">\n");
   FileWriteString(handle, "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n");
   FileWriteString(handle, "  <title>Reporte Historial - " + AccountInfoString(ACCOUNT_NAME) + "</title>\n");
   FileWriteString(handle, "  <style>\n");
   // Reset y base
   FileWriteString(handle, "    * { box-sizing: border-box; margin: 0; padding: 0; }\n");
   FileWriteString(handle, "    body {\n");
   FileWriteString(handle, "      font-family: 'Segoe UI', -apple-system, Arial, sans-serif;\n");
   FileWriteString(handle, "      font-size: 12px;\n");
   FileWriteString(handle, "      background: #0a0a0a;\n");
   FileWriteString(handle, "      color: #e5e5e5;\n");
   FileWriteString(handle, "      padding: 24px;\n");
   FileWriteString(handle, "    }\n");
   // Contenedor principal
   FileWriteString(handle, "    .container {\n");
   FileWriteString(handle, "      max-width: 1600px;\n");
   FileWriteString(handle, "      margin: 0 auto;\n");
   FileWriteString(handle, "      background: #111111;\n");
   FileWriteString(handle, "      padding: 28px;\n");
   FileWriteString(handle, "      border-radius: 14px;\n");
   FileWriteString(handle, "      border: 1px solid #1f1f1f;\n");
   FileWriteString(handle, "      box-shadow: 0 8px 40px rgba(0,0,0,0.6);\n");
   FileWriteString(handle, "    }\n");
   // Titulos
   FileWriteString(handle, "    h1 { color: #ffffff; font-size: 22px; font-weight: 700; letter-spacing: -0.3px; }\n");
   FileWriteString(handle, "    h1 .sub { font-size: 13px; color: #00d9ff; font-weight: 500; margin-left: 10px; }\n");
   FileWriteString(handle, "    .section-title {\n");
   FileWriteString(handle, "      font-size: 13px; font-weight: 700; color: #00d9ff;\n");
   FileWriteString(handle, "      text-transform: uppercase; letter-spacing: 1px;\n");
   FileWriteString(handle, "      margin: 28px 0 12px 0; padding-bottom: 7px;\n");
   FileWriteString(handle, "      border-bottom: 1px solid #222;\n");
   FileWriteString(handle, "    }\n");
   // Barra de informacion de cuenta
   FileWriteString(handle, "    .info-bar {\n");
   FileWriteString(handle, "      display: flex; flex-wrap: wrap; gap: 24px;\n");
   FileWriteString(handle, "      background: #0d0d0d;\n");
   FileWriteString(handle, "      border: 1px solid #1f1f1f;\n");
   FileWriteString(handle, "      border-left: 3px solid #00d9ff;\n");
   FileWriteString(handle, "      border-radius: 8px;\n");
   FileWriteString(handle, "      padding: 14px 18px;\n");
   FileWriteString(handle, "      margin: 16px 0 6px 0;\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "    .info-bar .item { display: flex; flex-direction: column; }\n");
   FileWriteString(handle, "    .info-bar .lbl { color: #666; font-size: 9.5px; text-transform: uppercase; letter-spacing: 0.8px; margin-bottom: 2px; }\n");
   FileWriteString(handle, "    .info-bar .val { color: #e5e5e5; font-weight: 600; font-size: 12.5px; }\n");
   // Tabla
   FileWriteString(handle, "    .tbl-wrap { overflow-x: auto; border-radius: 10px; border: 1px solid #1f1f1f; }\n");
   FileWriteString(handle, "    table {\n");
   FileWriteString(handle, "      border-collapse: collapse;\n");
   FileWriteString(handle, "      width: 100%;\n");
   FileWriteString(handle, "      font-size: 11.5px;\n");
   FileWriteString(handle, "      min-width: 1100px;\n");
   FileWriteString(handle, "    }\n");
   // Encabezados de tabla
   FileWriteString(handle, "    thead th {\n");
   FileWriteString(handle, "      background: #161616;\n");
   FileWriteString(handle, "      color: #00d9ff;\n");
   FileWriteString(handle, "      padding: 11px 9px;\n");
   FileWriteString(handle, "      text-align: center;\n");
   FileWriteString(handle, "      font-weight: 600;\n");
   FileWriteString(handle, "      white-space: nowrap;\n");
   FileWriteString(handle, "      border-bottom: 2px solid #00d9ff;\n");
   FileWriteString(handle, "      text-transform: uppercase;\n");
   FileWriteString(handle, "      font-size: 10px;\n");
   FileWriteString(handle, "      letter-spacing: 0.5px;\n");
   FileWriteString(handle, "    }\n");
   // Celdas del cuerpo
   FileWriteString(handle, "    tbody td {\n");
   FileWriteString(handle, "      padding: 7px 9px;\n");
   FileWriteString(handle, "      border-bottom: 1px solid #1a1a1a;\n");
   FileWriteString(handle, "      white-space: nowrap;\n");
   FileWriteString(handle, "      color: #cfcfcf;\n");
   FileWriteString(handle, "    }\n");
   // Filas alternas y hover
   FileWriteString(handle, "    tbody tr:nth-child(even) { background-color: #0d0d0d; }\n");
   FileWriteString(handle, "    tbody tr:hover { background-color: #16242a; }\n");
   // Alineacion de celdas
   FileWriteString(handle, "    .ta-c { text-align: center; }\n");
   FileWriteString(handle, "    .ta-r { text-align: right; }\n");
   FileWriteString(handle, "    .ta-l { text-align: left; }\n");
   // Estilos de tipo de operacion
   FileWriteString(handle, "    .buy  { color: #00d9ff; font-weight: bold; }\n");
   FileWriteString(handle, "    .sell { color: #fb5a6f; font-weight: bold; }\n");
   // Estilos de profit
   FileWriteString(handle, "    .profit-pos  { color: #00e08a; font-weight: bold; }\n");
   FileWriteString(handle, "    .profit-neg  { color: #fb5a6f; font-weight: bold; }\n");
   FileWriteString(handle, "    .profit-zero { color: #777; }\n");
   // W/L ratio coloreado por umbral 0.8
   FileWriteString(handle, "    .wl-good { color: #00e08a; font-weight: bold; }\n");
   FileWriteString(handle, "    .wl-bad  { color: #fb5a6f; font-weight: bold; }\n");
   // Magic Number destacado
   FileWriteString(handle, "    .magic-num {\n");
   FileWriteString(handle, "      color: #00d9ff;\n");
   FileWriteString(handle, "      font-weight: bold;\n");
   FileWriteString(handle, "      font-family: 'SF Mono', 'Courier New', monospace;\n");
   FileWriteString(handle, "      background: rgba(0,217,255,0.08);\n");
   FileWriteString(handle, "      padding: 2px 7px;\n");
   FileWriteString(handle, "      border-radius: 4px;\n");
   FileWriteString(handle, "      border: 1px solid rgba(0,217,255,0.25);\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "    .magic-zero { color: #666; font-family: 'Courier New', monospace; font-size: 10px; }\n");
   // Fila de totales
   FileWriteString(handle, "    .totals-row td {\n");
   FileWriteString(handle, "      background: #16242a !important;\n");
   FileWriteString(handle, "      font-weight: bold;\n");
   FileWriteString(handle, "      border-top: 2px solid #00d9ff;\n");
   FileWriteString(handle, "      color: #ffffff;\n");
   FileWriteString(handle, "    }\n");
   // Caja de resumen estadistico
   FileWriteString(handle, "    .summary-grid {\n");
   FileWriteString(handle, "      display: grid;\n");
   FileWriteString(handle, "      grid-template-columns: repeat(auto-fit, minmax(135px, 1fr));\n");
   FileWriteString(handle, "      gap: 12px;\n");
   FileWriteString(handle, "      margin-top: 6px;\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "    .summary-card {\n");
   FileWriteString(handle, "      background: #0d0d0d;\n");
   FileWriteString(handle, "      border: 1px solid #1f1f1f;\n");
   FileWriteString(handle, "      border-radius: 10px;\n");
   FileWriteString(handle, "      padding: 14px 12px;\n");
   FileWriteString(handle, "      text-align: center;\n");
   FileWriteString(handle, "      transition: border-color 0.2s;\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "    .summary-card:hover { border-color: #00d9ff; }\n");
   FileWriteString(handle, "    .summary-card .s-label {\n");
   FileWriteString(handle, "      font-size: 9.5px;\n");
   FileWriteString(handle, "      color: #666;\n");
   FileWriteString(handle, "      text-transform: uppercase;\n");
   FileWriteString(handle, "      letter-spacing: 0.8px;\n");
   FileWriteString(handle, "      margin-bottom: 6px;\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "    .summary-card .s-value {\n");
   FileWriteString(handle, "      font-size: 19px;\n");
   FileWriteString(handle, "      font-weight: 700;\n");
   FileWriteString(handle, "      color: #ffffff;\n");
   FileWriteString(handle, "    }\n");
   // Footer
   FileWriteString(handle, "    footer {\n");
   FileWriteString(handle, "      margin-top: 24px;\n");
   FileWriteString(handle, "      padding-top: 12px;\n");
   FileWriteString(handle, "      border-top: 1px solid #1f1f1f;\n");
   FileWriteString(handle, "      font-size: 10px;\n");
   FileWriteString(handle, "      color: #555;\n");
   FileWriteString(handle, "      text-align: right;\n");
   FileWriteString(handle, "    }\n");
   FileWriteString(handle, "  </style>\n");
   FileWriteString(handle, "</head>\n");
   FileWriteString(handle, "<body>\n");
   FileWriteString(handle, "<div class=\"container\">\n");

//=======================================================================
//  HTML: ENCABEZADO Y BARRA DE INFORMACION DE CUENTA
//=======================================================================
   FileWriteString(handle, "<h1>Reporte de Historial de Operaciones");
   FileWriteString(handle, "<span class=\"sub\">con Magic Number &mdash; MetaTrader 5</span></h1>\n");

   FileWriteString(handle, "<div class=\"info-bar\">\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Cuenta</span><span class=\"val\">" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Nombre</span><span class=\"val\">" + AccountInfoString(ACCOUNT_NAME) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Broker</span><span class=\"val\">" + AccountInfoString(ACCOUNT_COMPANY) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Servidor</span><span class=\"val\">" + AccountInfoString(ACCOUNT_SERVER) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Desde</span><span class=\"val\">" + TimeToString(InpStartDate, TIME_DATE) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Hasta</span><span class=\"val\">" + TimeToString(InpEndDate, TIME_DATE) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Moneda</span><span class=\"val\">" + currency + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Operaciones</span><span class=\"val\">" + IntegerToString(count) + "</span></div>\n");
   FileWriteString(handle, "  <div class=\"item\"><span class=\"lbl\">Bots activos</span><span class=\"val\">" + IntegerToString(botCount) + "</span></div>\n");
   FileWriteString(handle, "</div>\n");

//=======================================================================
//  HTML: TARJETAS DE RESUMEN GENERAL
//=======================================================================
   FileWriteString(handle, "<div class=\"section-title\">Resumen general</div>\n");
   FileWriteString(handle, "<div class=\"summary-grid\">\n");

   WriteSummaryCard(handle, "Profit Neto", DoubleToString(totalProfit, 2) + " " + currency, ProfitCSS(totalProfit));
   WriteSummaryCard(handle, "Comision Total", DoubleToString(totalComm, 2) + " " + currency, "");
   WriteSummaryCard(handle, "Swap Total", DoubleToString(totalSwap, 2) + " " + currency, "");
   WriteSummaryCard(handle, "Total Ops.", IntegerToString(count), "");
   WriteSummaryCard(handle, "Ganadoras", IntegerToString(countWin), "profit-pos");
   WriteSummaryCard(handle, "Perdedoras", IntegerToString(countLoss), "profit-neg");
   WriteSummaryCard(handle, "Break-Even", IntegerToString(countBE), "profit-zero");
   WriteSummaryCard(handle, "Win Rate", DoubleToString(winRate, 1) + "%", "");
   WriteSummaryCard(handle, "Profit Factor", (profitFactor > 0.0 ? DoubleToString(profitFactor, 2) : "&mdash;"), (profitFactor >= 1.0 ? "profit-pos" : "profit-neg"));

   FileWriteString(handle, "</div>\n"); // cierre .summary-grid

//=======================================================================
//  HTML: TABLA RESUMEN POR BOT (agregada por Magic Number)
//=======================================================================
   FileWriteString(handle, "<div class=\"section-title\">Resumen por Bot (Magic Number)</div>\n");
   FileWriteString(handle, "<div class=\"tbl-wrap\">\n");
   FileWriteString(handle, "<table>\n");
   FileWriteString(handle, "<thead>\n<tr>\n");
   FileWriteString(handle, "  <th>&#9733; Magic</th>\n");
   FileWriteString(handle, "  <th>S&iacute;mbolo</th>\n");
   FileWriteString(handle, "  <th>Trades</th>\n");
   FileWriteString(handle, "  <th>Gan.</th>\n");
   FileWriteString(handle, "  <th>Perd.</th>\n");
   FileWriteString(handle, "  <th>Win Rate</th>\n");
   FileWriteString(handle, "  <th>Avg Win</th>\n");
   FileWriteString(handle, "  <th>Avg Loss</th>\n");
   FileWriteString(handle, "  <th>W / L</th>\n");
   FileWriteString(handle, "  <th>Break-even WR</th>\n");
   FileWriteString(handle, "  <th>Net (" + currency + ")</th>\n");
   FileWriteString(handle, "</tr>\n</thead>\n<tbody>\n");

   for(int i = 0; i < botCount; i++)
     {
      double avgWin  = (bots[i].wins   > 0) ? (bots[i].winSum  / bots[i].wins)   : 0.0;
      double avgLoss = (bots[i].losses > 0) ? (bots[i].lossSum / bots[i].losses) : 0.0;
      double botWR   = (bots[i].trades > 0) ? ((double)bots[i].wins / bots[i].trades) * 100.0 : 0.0;

      //--- W/L ratio
      string wlStr, wlCSS;
      if(bots[i].losses == 0 && bots[i].wins > 0)
        { wlStr = "&infin;"; wlCSS = "wl-good"; }
      else if(avgLoss > 0.0)
        {
         double wl = avgWin / avgLoss;
         wlStr = DoubleToString(wl, 2);
         wlCSS = (wl >= 0.8) ? "wl-good" : "wl-bad";
        }
      else
        { wlStr = "&mdash;"; wlCSS = ""; }

      //--- Break-even WR = AvgLoss / (AvgWin + AvgLoss)
      string beStr;
      if(avgWin > 0.0 || avgLoss > 0.0)
         beStr = DoubleToString((avgLoss / (avgWin + avgLoss)) * 100.0, 1) + "%";
      else
         beStr = "&mdash;";

      //--- Magic / Manual
      string magicCell;
      if(bots[i].magic == 0)
         magicCell = "<span class=\"magic-zero\">Manual</span>";
      else
         magicCell = "<span class=\"magic-num\">" + IntegerToString(bots[i].magic) + "</span>";

      FileWriteString(handle, "<tr class=\"bot-row\">\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + magicCell + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-l\">" + bots[i].symbol + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + IntegerToString(bots[i].trades) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c profit-pos\">" + IntegerToString(bots[i].wins) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c profit-neg\">" + IntegerToString(bots[i].losses) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + DoubleToString(botWR, 1) + "%</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + (bots[i].wins   > 0 ? DoubleToString(avgWin, 2)  : "&mdash;") + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + (bots[i].losses > 0 ? DoubleToString(avgLoss, 2) : "&mdash;") + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c " + wlCSS + "\">" + wlStr + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + beStr + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r " + ProfitCSS(bots[i].net) + "\">" + DoubleToString(bots[i].net, 2) + "</td>\n");
      FileWriteString(handle, "</tr>\n");
     }

   FileWriteString(handle, "</tbody>\n</table>\n");
   FileWriteString(handle, "</div>\n"); // cierre .tbl-wrap

//=======================================================================
//  HTML: TABLA DETALLE DE OPERACIONES
//=======================================================================
   FileWriteString(handle, "<div class=\"section-title\">Detalle de operaciones</div>\n");
   FileWriteString(handle, "<div class=\"tbl-wrap\">\n");
   FileWriteString(handle, "<table>\n");

   // --- Cabecera de la tabla ---
   FileWriteString(handle, "<thead>\n<tr>\n");
   FileWriteString(handle, "  <th>#</th>\n");
   FileWriteString(handle, "  <th>Ticket</th>\n");
   FileWriteString(handle, "  <th>Apertura</th>\n");
   FileWriteString(handle, "  <th>Tipo</th>\n");
   FileWriteString(handle, "  <th>Volumen</th>\n");
   FileWriteString(handle, "  <th>S&iacute;mbolo</th>\n");
   FileWriteString(handle, "  <th>Precio Apertura</th>\n");
   FileWriteString(handle, "  <th>S / L</th>\n");
   FileWriteString(handle, "  <th>T / P</th>\n");
   FileWriteString(handle, "  <th>Cierre</th>\n");
   FileWriteString(handle, "  <th>Precio Cierre</th>\n");
   FileWriteString(handle, "  <th>Comisi&oacute;n</th>\n");
   FileWriteString(handle, "  <th>Swap</th>\n");
   FileWriteString(handle, "  <th>Profit (" + currency + ")</th>\n");
   FileWriteString(handle, "  <th>&#9733; Magic Number</th>\n");
   FileWriteString(handle, "</tr>\n</thead>\n");

   // --- Cuerpo de la tabla: una fila por operacion cerrada ---
   FileWriteString(handle, "<tbody>\n");

   for(int i = 0; i < count; i++)
     {
      //--- Obtener precision decimal del simbolo (digits)
      //    Si el simbolo no esta en MarketWatch, SymbolInfoInteger devuelve 0
      int digits = (int)SymbolInfoInteger(trades[i].symbol, SYMBOL_DIGITS);
      if(digits <= 0)
         digits = 5; // Precision por defecto para Forex

      //--- Clase CSS para tipo de operacion
      string typeCSS = (trades[i].type == "Buy") ? "buy" : "sell";

      //--- Clase y texto del Magic Number
      string magicText, magicCSS;
      if(trades[i].magic == 0)
        {
         magicText = "Manual";
         magicCSS  = "magic-zero";
        }
      else
        {
         magicText = IntegerToString(trades[i].magic);
         magicCSS  = "magic-num";
        }

      FileWriteString(handle, "<tr>\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + IntegerToString(i + 1) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + IntegerToString((long)trades[i].posTicket) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + DateToStr(trades[i].openTime) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c " + typeCSS + "\">" + trades[i].type + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + DoubleToString(trades[i].volume, 2) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-l\">" + trades[i].symbol + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + PriceToStr(trades[i].openPrice, digits) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + PriceToStr(trades[i].sl, digits) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + PriceToStr(trades[i].tp, digits) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c\">" + DateToStr(trades[i].closeTime) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + PriceToStr(trades[i].closePrice, digits) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + DoubleToString(trades[i].commission, 2) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r\">" + DoubleToString(trades[i].swap, 2) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-r " + ProfitCSS(trades[i].profit) + "\">" + DoubleToString(trades[i].profit, 2) + "</td>\n");
      FileWriteString(handle, "  <td class=\"ta-c\"><span class=\"" + magicCSS + "\">" + magicText + "</span></td>\n");
      FileWriteString(handle, "</tr>\n");
     }

   // --- Fila de TOTALES al pie de la tabla ---
   FileWriteString(handle, "<tr class=\"totals-row\">\n");
   FileWriteString(handle, "  <td class=\"ta-c\" colspan=\"11\"><b>TOTALES</b></td>\n");
   FileWriteString(handle, "  <td class=\"ta-r\"><b>" + DoubleToString(totalComm,   2) + "</b></td>\n");
   FileWriteString(handle, "  <td class=\"ta-r\"><b>" + DoubleToString(totalSwap,   2) + "</b></td>\n");
   FileWriteString(handle, "  <td class=\"ta-r " + ProfitCSS(totalProfit) + "\"><b>" + DoubleToString(totalProfit, 2) + "</b></td>\n");
   FileWriteString(handle, "  <td class=\"ta-c\">&mdash;</td>\n");
   FileWriteString(handle, "</tr>\n");

   FileWriteString(handle, "</tbody>\n</table>\n");
   FileWriteString(handle, "</div>\n"); // cierre .tbl-wrap

//=======================================================================
//  HTML: FOOTER Y CIERRE DEL DOCUMENTO
//=======================================================================
   FileWriteString(handle, "<footer>");
   FileWriteString(handle, "Generado el " + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS));
   FileWriteString(handle, " &nbsp;|&nbsp; MetaTrader 5 &nbsp;|&nbsp; ReporteHistorialMagic.mq5 v2.00");
   FileWriteString(handle, "</footer>\n");
   FileWriteString(handle, "</div>\n"); // cierre .container
   FileWriteString(handle, "</body>\n</html>\n");

//--- Cerrar el archivo correctamente para volcar el buffer al disco
   FileClose(handle);

//=======================================================================
//  CONFIRMACION EN LA PESTANA DE EXPERTOS (Experts tab)
//=======================================================================
   string filePath = TerminalInfoString(TERMINAL_DATA_PATH) + "\\MQL5\\Files\\" + InpFileName;
   double netResult = totalProfit + totalComm + totalSwap;

   Print("====================================================");
   Print(" REPORTE GENERADO EXITOSAMENTE");
   Print("====================================================");
   Print(" Operaciones exportadas  : ", count);
   Print(" Bots distintos (magic)  : ", botCount);
   Print(" Ganadoras / Perdedoras  : ", countWin, " / ", countLoss);
   Print(" Win Rate                : ", DoubleToString(winRate, 1), "%");
   Print(" Profit Factor           : ", DoubleToString(profitFactor, 2));
   Print(" Profit total            : ", DoubleToString(totalProfit, 2), " ", currency);
   Print(" Comision total          : ", DoubleToString(totalComm,   2), " ", currency);
   Print(" Swap total              : ", DoubleToString(totalSwap,   2), " ", currency);
   Print(" Resultado neto          : ", DoubleToString(netResult,   2), " ", currency);
   Print("----------------------------------------------------");
   Print(" Archivo guardado en:");
   Print("  ", filePath);
   Print("====================================================");
  }

//+------------------------------------------------------------------+
//| Escribe una tarjeta de resumen en el grid de estadisticas        |
//+------------------------------------------------------------------+
void WriteSummaryCard(int handle, string label, string value, string valueCSS)
  {
   FileWriteString(handle, "  <div class=\"summary-card\">\n");
   FileWriteString(handle, "    <div class=\"s-label\">" + label + "</div>\n");
   if(StringLen(valueCSS) > 0)
      FileWriteString(handle, "    <div class=\"s-value " + valueCSS + "\">" + value + "</div>\n");
   else
      FileWriteString(handle, "    <div class=\"s-value\">" + value + "</div>\n");
   FileWriteString(handle, "  </div>\n");
  }
//+------------------------------------------------------------------+
