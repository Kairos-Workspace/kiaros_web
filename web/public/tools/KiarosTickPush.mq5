//+------------------------------------------------------------------+
//| KiarosTickPush.mq5                                              |
//| 1) Pushes bid/ask ticks → /api/mt5/tick (SL/TP + live mid snap)   |
//| 2) Pushes closed M1 OHLC → /api/mt5/candles (pattern detection)   |
//| 3) Polls pending gold setup charts → ChartScreenShot upload      |
//|    (Scalp 5m/15m, Swing 1h, BBMA/SMC)                             |
//|                                                                    |
//| VPS: attach this EA on an XAUUSD chart. On each 5m/15m/1h close  |
//| the candles API dispatches the GitHub signals engine.              |
//|                                                                    |
//| Allow WebRequest for ApiUrl / CandleApiUrl / Chart* origin and     |
//| https://api.telegram.org                                           |
//| Tools → Options → Expert Advisors                                  |
//| WebRequest origin: https://kairos-fx-ai.vercel.app         |
//+------------------------------------------------------------------+
#property strict
#property version   "1.32"
#include "KiarosTelegram.mqh"

input string AppSymbol         = "XAUUSD";
input string ApiUrl            = "https://kairos-fx-ai.vercel.app/api/mt5/tick";
input string CandleApiUrl      = "https://kairos-fx-ai.vercel.app/api/mt5/candles";
input string ChartPendingUrl   = "https://kairos-fx-ai.vercel.app/api/mt5/charts/pending";
input string ChartUploadUrl    = "https://kairos-fx-ai.vercel.app/api/mt5/chart";
input string OpenApiUrl        = "https://kairos-fx-ai.vercel.app/api/mt5/open";
input string OutcomeApiUrl     = "https://kairos-fx-ai.vercel.app/api/mt5/outcome";
input string WebhookSecret     = ""; // Set MT5_WEBHOOK_SECRET from Vercel in EA inputs.
// 500ms keeps SL/TP responsive on gold while cutting Vercel tick flood ~3×.
// MinPriceMove stays 0 so any move in the window still posts (no missed levels).
input int    MinIntervalMs     = 500;
input double MinPriceMove      = 0.0;
input int    BackfillBars      = 2000;  // closed M1 bars sent on init (chunked)
input bool   UploadPendingCharts = false; // legacy setup poll (gold EAs self-upload)
input bool   UploadOutcomeCharts = true;  // TP3/SL ChartScreenShot → Telegram
input int    ChartPollSec      = 20;    // how often to ask for pending setups
input int    ChartWidth        = 1280;  // terminal-style screenshot width
input int    ChartHeight       = 720;
input int    ChartBarsVisible  = 60;    // left pad for annotation lines
input int    ChartScale        = 2;     // normal MT5 zoom (0=max in … 5=out)

double   lastSentMid    = 0.0;
ulong    lastSentTick   = 0;
int      tickFailCount  = 0;
datetime lastClosedBar  = 0;
datetime lastChartPoll  = 0;
long     ticksSeen      = 0;
long     sendsOk        = 0;
long     sendsFailed    = 0;
long     candleSendsOk  = 0;
long     candleFails    = 0;
long     chartUploadsOk = 0;
long     chartFails     = 0;
int      lastStatus     = 0;
int      lastCandleHttp = 0;
int      lastChartHttp  = 0;
string   lastChartStatus = "idle";
datetime lastOpenPoll    = 0;
int      openCount       = 0;

struct OpenTrade
  {
   string id;
   string timeframe;
   string direction;
   string status;
   double entry;
   double stop;
   double tp1;
   double tp2;
   double tp3;
   bool   hit1;
   bool   hit2;
  };
OpenTrade openTrades[];

string AuthHeaders()
  {
   return "Content-Type: application/json\r\n"
          "Authorization: Bearer " + WebhookSecret + "\r\n";
  }

string AuthHeadersGet()
  {
   return "Authorization: Bearer " + WebhookSecret + "\r\n";
  }

int HttpPost(const string url, const string body, string &responseBody, const int timeoutMs = 2500)
  {
   char post[];
   char result[];
   string resultHeaders;
   StringToCharArray(body, post, 0, StringLen(body));
   int status = WebRequest("POST", url, AuthHeaders(), timeoutMs, post, result, resultHeaders);
   responseBody = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   return status;
  }

int HttpGet(const string url, string &responseBody)
  {
   char post[];
   char result[];
   string resultHeaders;
   ArrayResize(post, 0);
   int status = WebRequest("GET", url, AuthHeadersGet(), 15000, post, result, resultHeaders);
   responseBody = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   return status;
  }

void UpdateStatusComment()
  {
   Comment(StringFormat(
      "KiarosTickPush | ticks OK:%d fail:%d | candles OK:%d fail:%d | charts OK:%d fail:%d | mid:%.2f | lastBar:%s | %s",
      sendsOk, sendsFailed, candleSendsOk, candleFails, chartUploadsOk, chartFails,
      lastSentMid, TimeToString(lastClosedBar, TIME_DATE|TIME_MINUTES), lastChartStatus));
  }

string CandleJson(const int shift)
  {
   datetime t = iTime(_Symbol, PERIOD_M1, shift);
   double o = iOpen(_Symbol, PERIOD_M1, shift);
   double h = iHigh(_Symbol, PERIOD_M1, shift);
   double l = iLow(_Symbol, PERIOD_M1, shift);
   double c = iClose(_Symbol, PERIOD_M1, shift);
   long vol = iTickVolume(_Symbol, PERIOD_M1, shift);
   return StringFormat(
      "{\"open_time\":%d,\"open\":%.5f,\"high\":%.5f,\"low\":%.5f,\"close\":%.5f,\"volume\":%d}",
      (int)t, o, h, l, c, (int)vol);
  }

bool PushCandlesJson(const string candlesArrayJson)
  {
   string body = StringFormat(
      "{\"symbol\":\"%s\",\"timeframe\":\"1m\",\"candles\":%s}",
      AppSymbol, candlesArrayJson);
   string resp = "";
   // Candles payloads are large; default HttpPost timeout (2.5s) causes MT5
   // internal HTTP 1003 when Vercel/Supabase is cold. Use 30s like BBMA.
   lastCandleHttp = HttpPost(CandleApiUrl, body, resp, 30000);
   if(lastCandleHttp == 200)
     {
      candleSendsOk++;
      return true;
     }
   candleFails++;
   if(lastCandleHttp == -1)
      Print("KiarosTickPush: candle WebRequest failed, error ", GetLastError());
   else
      Print("KiarosTickPush: candle API HTTP ", lastCandleHttp);
   return false;
  }

void BackfillClosedM1()
  {
   const int chunk = 400;
   int total = Bars(_Symbol, PERIOD_M1);
   int n = BackfillBars;
   if(n < 60) n = 60;
   if(total <= 1) return;
   if(n > total - 1) n = total - 1;

   int sent = 0;
   for(int endShift = n; endShift >= 1; endShift -= chunk)
     {
      int startShift = endShift - chunk + 1;
      if(startShift < 1) startShift = 1;
      string arr = "[";
      for(int shift = endShift; shift >= startShift; shift--)
        {
         if(shift < endShift) arr += ",";
         arr += CandleJson(shift);
        }
      arr += "]";
      if(!PushCandlesJson(arr))
        {
         Print("KiarosTickPush: backfill stopped early after ", sent, " bars");
         return;
        }
      sent += (endShift - startShift + 1);
     }
   lastClosedBar = iTime(_Symbol, PERIOD_M1, 1);
   Print("KiarosTickPush: backfilled ", sent, " closed M1 bars");
  }

void MaybePushClosedM1()
  {
   // Snapshot closed bars BEFORE any WebRequest. iTime shifts slide when a new
   // M1 forms during a slow candles POST (common when the API awaits GitHub
   // dispatch). Writing lastClosedBar from iTime(s) AFTER the HTTP used to
   // jump past unsent minutes and permanently leave 120s holes in Storage.
   datetime closed = iTime(_Symbol, PERIOD_M1, 1);
   if(closed <= 0 || closed == lastClosedBar) return;

   const int maxCatchUp = 20; // BackfillClosedM1 covers bigger gaps at init
   datetime times[];
   string   bodies[];
   ArrayResize(times, 0);
   ArrayResize(bodies, 0);

   for(int s = 1; s <= maxCatchUp; s++)
     {
      datetime t = iTime(_Symbol, PERIOD_M1, s);
      if(t <= 0) break;
      if(lastClosedBar > 0 && t <= lastClosedBar) break;
      int n = ArraySize(times);
      ArrayResize(times, n + 1);
      ArrayResize(bodies, n + 1);
      times[n] = t;          // [0]=newest … [n]=oldest
      bodies[n] = CandleJson(s);
     }
   if(ArraySize(times) == 0) return;

   // One POST, oldest→newest: Storage stays contiguous; bar-close.ts scans
   // every candle in the push for 5m/15m/1h engine dispatch.
   string arr = "[";
   for(int i = ArraySize(bodies) - 1; i >= 0; i--)
     {
      if(i < ArraySize(bodies) - 1) arr += ",";
      arr += bodies[i];
     }
   arr += "]";

   if(!PushCandlesJson(arr))
      return; // leave lastClosedBar unchanged; retry next tick
   lastClosedBar = times[0]; // newest bar we actually snapshotted
  }

ENUM_TIMEFRAMES PeriodFromMinutes(const int minutes)
  {
   if(minutes == 1) return PERIOD_M1;
   if(minutes == 5) return PERIOD_M5;
   if(minutes == 15) return PERIOD_M15;
   if(minutes == 60) return PERIOD_H1;
   return PERIOD_CURRENT;
  }

string ExtractJsonString(const string json, const string key, const int fromPos = 0)
  {
   string needle = "\"" + key + "\":\"";
   int p = StringFind(json, needle, fromPos);
   if(p < 0) return "";
   p += StringLen(needle);
   int end = StringFind(json, "\"", p);
   if(end < 0) return "";
   return StringSubstr(json, p, end - p);
  }

double ExtractJsonNumber(const string json, const string key, const int fromPos = 0)
  {
   string needle = "\"" + key + "\":";
   int p = StringFind(json, needle, fromPos);
   if(p < 0) return 0;
   p += StringLen(needle);
   while(p < StringLen(json) && (StringGetCharacter(json, p) == ' ' || StringGetCharacter(json, p) == '\t'))
      p++;
   int end = p;
   while(end < StringLen(json))
     {
      ushort ch = StringGetCharacter(json, end);
      if((ch >= '0' && ch <= '9') || ch == '.' || ch == '-' || ch == '+')
         end++;
      else
         break;
     }
   return StringToDouble(StringSubstr(json, p, end - p));
  }

void ChartPinsClear()
  {
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "QTP_") == 0)
         ObjectDelete(0, name);
     }
  }

void ChartPinsClearId(const long chartId)
  {
   int total = ObjectsTotal(chartId, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(chartId, i, 0, -1);
      if(StringFind(name, "QTP_") == 0)
         ObjectDelete(chartId, name);
     }
  }

datetime SnapBarTime(const ENUM_TIMEFRAMES tf, const datetime t)
  {
   if(t <= 0) return 0;
   int sh = iBarShift(_Symbol, tf, t, false);
   if(sh < 0) return t;
   datetime bt = iTime(_Symbol, tf, sh);
   return bt > 0 ? bt : t;
  }

void DrawHLine(const long chartId, const string name, const datetime t0,
               const datetime t1, const double price, const color clr,
               const int style, const int width)
  {
   ObjectDelete(chartId, name);
   if(price <= 0.0 || t1 <= t0) return;
   if(!ObjectCreate(chartId, name, OBJ_TREND, 0, t0, price, t1, price)) return;
   ObjectSetInteger(chartId, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(chartId, name, OBJPROP_STYLE, style);
   ObjectSetInteger(chartId, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(chartId, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(chartId, name, OBJPROP_BACK, false);
   ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
  }

void DrawLabel(const long chartId, const string name, const datetime t,
               const double price, const string text, const color clr,
               const ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_LOWER)
  {
   ObjectDelete(chartId, name);
   if(price <= 0.0 || t <= 0) return;
   if(!ObjectCreate(chartId, name, OBJ_TEXT, 0, t, price)) return;
   ObjectSetString(chartId, name, OBJPROP_TEXT, " " + text + " ");
   ObjectSetInteger(chartId, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(chartId, name, OBJPROP_FONTSIZE, 10);
   ObjectSetString(chartId, name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(chartId, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(chartId, name, OBJPROP_BACK, false);
  }

void DrawZone(const long chartId, const string tag, const datetime t0,
              const datetime t1, const double high, const double low,
              const color border, const color fill, const string label)
  {
   string name = "QTP_" + tag;
   ObjectDelete(chartId, name);
   if(high <= low || t1 <= t0) return;
   if(!ObjectCreate(chartId, name, OBJ_RECTANGLE, 0, t0, high, t1, low)) return;
   ObjectSetInteger(chartId, name, OBJPROP_COLOR, border);
   ObjectSetInteger(chartId, name, OBJPROP_STYLE, STYLE_DASH);
   ObjectSetInteger(chartId, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(chartId, name, OBJPROP_FILL, true);
   ObjectSetInteger(chartId, name, OBJPROP_BACK, true);
   ObjectSetInteger(chartId, name, OBJPROP_BGCOLOR, fill);
   ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
   DrawLabel(chartId, name + "_lbl", t0, high, label, border, ANCHOR_LEFT_LOWER);
  }

void DrawArrow(const long chartId, const string name, const datetime t,
               const double price, const bool up, const color clr)
  {
   ObjectDelete(chartId, name);
   if(price <= 0.0 || t <= 0) return;
   ENUM_OBJECT kind = up ? OBJ_ARROW_UP : OBJ_ARROW_DOWN;
   if(!ObjectCreate(chartId, name, kind, 0, t, price)) return;
   ObjectSetInteger(chartId, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(chartId, name, OBJPROP_WIDTH, 3);
   ObjectSetInteger(chartId, name, OBJPROP_ANCHOR,
                    up ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
  }

int SplitCsv(const string csv, string &parts[])
  {
   ArrayResize(parts, 0);
   if(StringLen(csv) < 1) return 0;
   string work = csv;
   StringReplace(work, " ", "");
   string tmp[];
   int count = StringSplit(work, ',', tmp);
   if(count <= 0) return 0;
   ArrayResize(parts, count);
   for(int i = 0; i < count; i++)
      parts[i] = tmp[i];
   return count;
  }

// Moving cloud = stepped rectangles between consecutive (t, lo, hi) points.
// Flat cloud_high/cloud_low is only a fallback when series is missing.
int DrawCloudBand(const long chartId, const string tCsv, const string loCsv,
                  const string hiCsv, const color border, const color fill)
  {
   string ts[], los[], his[];
   int nt = SplitCsv(tCsv, ts);
   int nlo = SplitCsv(loCsv, los);
   int nhi = SplitCsv(hiCsv, his);
   int n = nt;
   if(nlo < n) n = nlo;
   if(nhi < n) n = nhi;
   if(n < 2) return 0;

   int drawn = 0;
   for(int i = 0; i < n - 1; i++)
     {
      datetime t0 = (datetime)StringToInteger(ts[i]);
      datetime t1 = (datetime)StringToInteger(ts[i + 1]);
      double lo = StringToDouble(los[i]);
      double hi = StringToDouble(his[i]);
      if(t1 <= t0 || hi <= lo) continue;
      string tag = "cloud_" + IntegerToString(i);
      string name = "QTP_" + tag;
      ObjectDelete(chartId, name);
      if(!ObjectCreate(chartId, name, OBJ_RECTANGLE, 0, t0, hi, t1, lo))
         continue;
      ObjectSetInteger(chartId, name, OBJPROP_COLOR, border);
      ObjectSetInteger(chartId, name, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(chartId, name, OBJPROP_WIDTH, 1);
      ObjectSetInteger(chartId, name, OBJPROP_FILL, true);
      ObjectSetInteger(chartId, name, OBJPROP_BACK, true);
      ObjectSetInteger(chartId, name, OBJPROP_BGCOLOR, fill);
      ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
      drawn++;
     }
   if(drawn > 0)
     {
      datetime tLabel = (datetime)StringToInteger(ts[0]);
      double hi0 = StringToDouble(his[0]);
      DrawLabel(chartId, "QTP_cloud_lbl", tLabel, hi0, "Cloud", border,
                ANCHOR_LEFT_LOWER);
     }
   return drawn;
  }

void CollectCsvPrices(const string loCsv, const string hiCsv,
                      double &prices[], int &n)
  {
   string los[], his[];
   int nlo = SplitCsv(loCsv, los);
   int nhi = SplitCsv(hiCsv, his);
   for(int i = 0; i < nlo; i++)
     {
      double v = StringToDouble(los[i]);
      if(v > 0.0)
        {
         ArrayResize(prices, n + 1);
         prices[n++] = v;
        }
     }
   for(int i = 0; i < nhi; i++)
     {
      double v = StringToDouble(his[i]);
      if(v > 0.0)
        {
         ArrayResize(prices, n + 1);
         prices[n++] = v;
        }
     }
  }

datetime CloudSeriesLeft(const string tCsv)
  {
   string ts[];
   if(SplitCsv(tCsv, ts) < 1) return 0;
   return (datetime)StringToInteger(ts[0]);
  }

void StripForeignIndicators(const long chartId)
  {
   int windows = (int)ChartGetInteger(chartId, CHART_WINDOWS_TOTAL);
   if(windows < 1) windows = 1;
   for(int w = windows - 1; w >= 0; w--)
     {
      int total = ChartIndicatorsTotal(chartId, w);
      for(int i = total - 1; i >= 0; i--)
        {
         string name = ChartIndicatorName(chartId, w, i);
         if(StringLen(name) > 0)
            ChartIndicatorDelete(chartId, w, name);
        }
     }
  }

void ChartClearAllObjects(const long chartId)
  {
   int total = ObjectsTotal(chartId, -1, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(chartId, i, -1, -1);
      if(StringLen(name) > 0)
         ObjectDelete(chartId, name);
     }
  }

void ApplyTerminalLook(const long chartId)
  {
   // Same vibe as the live XAUUSD window: black, white bodies, lime wicks/volume.
   ChartSetInteger(chartId, CHART_AUTOSCROLL, true);
   ChartSetInteger(chartId, CHART_SHIFT, true);
   ChartSetDouble(chartId, CHART_SHIFT_SIZE, 10.0);
   ChartSetInteger(chartId, CHART_SHOW_GRID, false);
   ChartSetInteger(chartId, CHART_SHOW_VOLUMES, (long)CHART_VOLUME_TICK);
   ChartSetInteger(chartId, CHART_MODE, (long)CHART_CANDLES);
   ChartSetInteger(chartId, CHART_FOREGROUND, false);
   ChartSetInteger(chartId, CHART_SHOW_PERIOD_SEP, false);
   ChartSetInteger(chartId, CHART_SHOW_TRADE_LEVELS, true);
   ChartSetInteger(chartId, CHART_COLOR_BACKGROUND, clrBlack);
   ChartSetInteger(chartId, CHART_COLOR_FOREGROUND, clrWhite);
   ChartSetInteger(chartId, CHART_COLOR_GRID, C'40,40,40');
   ChartSetInteger(chartId, CHART_COLOR_CANDLE_BULL, clrWhite);
   ChartSetInteger(chartId, CHART_COLOR_CANDLE_BEAR, clrBlack);
   ChartSetInteger(chartId, CHART_COLOR_CHART_UP, clrLime);
   ChartSetInteger(chartId, CHART_COLOR_CHART_DOWN, clrLime);
   ChartSetInteger(chartId, CHART_COLOR_VOLUME, clrLime);
   ChartSetInteger(chartId, CHART_SCALE, ChartScale);
  }

void ZoomToSetup(const long chartId, const ENUM_TIMEFRAMES tf,
                 const double &prices[], const int priceCount)
  {
   ApplyTerminalLook(chartId);
   ChartNavigate(chartId, CHART_END, 0);
   ChartRedraw(chartId);
   Sleep(150);

   long visible = ChartGetInteger(chartId, CHART_WIDTH_IN_BARS);
   Print("KiarosTickPush: zoom visible_bars=", visible,
         " win_px=", ChartGetInteger(chartId, CHART_WIDTH_IN_PIXELS),
         " scale=", ChartGetInteger(chartId, CHART_SCALE));

   // Mild Y-frame around the setup so TP/SL stay in view — still looks like MT5.
   if(priceCount > 0)
     {
      double lo = 0.0;
      double hi = 0.0;
      bool any = false;
      for(int i = 0; i < priceCount; i++)
        {
         if(prices[i] <= 0.0) continue;
         if(!any) { lo = hi = prices[i]; any = true; continue; }
         if(prices[i] < lo) lo = prices[i];
         if(prices[i] > hi) hi = prices[i];
        }
      if(any)
        {
         double span = hi - lo;
         if(span <= 0.0) span = MathMax(hi * 0.0005, _Point * 50);
         double pad = MathMax(span * 0.35, _Point * 80);
         ChartSetInteger(chartId, CHART_SCALEFIX, true);
         ChartSetInteger(chartId, CHART_SCALEFIX_11, false);
         ChartSetDouble(chartId, CHART_FIXED_MIN, lo - pad);
         ChartSetDouble(chartId, CHART_FIXED_MAX, hi + pad);
        }
     }

   ChartSetInteger(chartId, CHART_SCALE, ChartScale);
   ChartRedraw(chartId);
   Sleep(400);
   ChartRedraw(chartId);
  }

string OpenShotChart(const ENUM_TIMEFRAMES tf, long &chartId)
  {
   // Real ChartOpen — normal MT5 terminal look (as-is screenshot).
   chartId = ChartOpen(_Symbol, tf);
   if(chartId <= 0)
     {
      Print("KiarosTickPush: ChartOpen failed ", GetLastError());
      return "";
     }
   ChartSetInteger(chartId, CHART_BRING_TO_TOP, true);
   int waits = 0;
   while(Bars(_Symbol, tf) < 80 && waits < 50)
     {
      Sleep(100);
      waits++;
     }
   StripForeignIndicators(chartId);
   ChartClearAllObjects(chartId);
   ApplyTerminalLook(chartId);
   ChartNavigate(chartId, CHART_END, 0);
   ChartRedraw(chartId);
   Sleep(500);
   return "chartopen";
  }

void CloseShotChart(const string marker, const long chartId)
  {
   if(chartId > 0 && marker == "chartopen")
      ChartClose(chartId);
  }

// Brace-matched object extract so long CSV string fields stay intact.
string ExtractJsonObjectFromId(const string json, const int idPos)
  {
   int objStart = idPos;
   for(int back = idPos; back >= 0 && back > idPos - 120; back--)
     {
      if(StringGetCharacter(json, back) == '{')
        {
         objStart = back;
         break;
        }
     }
   int depth = 0;
   bool inStr = false;
   for(int i = objStart; i < StringLen(json); i++)
     {
      ushort ch = StringGetCharacter(json, i);
      if(ch == '"' && (i == 0 || StringGetCharacter(json, i - 1) != '\\'))
         inStr = !inStr;
      if(inStr) continue;
      if(ch == '{') depth++;
      else if(ch == '}')
        {
         depth--;
         if(depth == 0)
            return StringSubstr(json, objStart, i - objStart + 1);
        }
     }
   return "";
  }

bool ProcessOnePending(const string block)
  {
   string id = ExtractJsonString(block, "id");
   if(StringLen(id) < 8) return false;
   int periodMin = (int)ExtractJsonNumber(block, "period_minutes");
   double entry = ExtractJsonNumber(block, "entry");
   double stop = ExtractJsonNumber(block, "stop_loss");
   double tp1 = ExtractJsonNumber(block, "take_profit");
   double tp2 = ExtractJsonNumber(block, "take_profit_2");
   double tp3 = ExtractJsonNumber(block, "take_profit_3");
   string direction = ExtractJsonString(block, "direction");
   bool isBuy = (direction != "short");

   double fvgTop = ExtractJsonNumber(block, "fvg_top");
   double fvgBot = ExtractJsonNumber(block, "fvg_bottom");
   datetime fvgStart = (datetime)ExtractJsonNumber(block, "fvg_start");
   datetime fvgEnd = (datetime)ExtractJsonNumber(block, "fvg_end");
   double sweepLevel = ExtractJsonNumber(block, "sweep_level");
   double sweepLow = ExtractJsonNumber(block, "sweep_low");
   double sweepHigh = ExtractJsonNumber(block, "sweep_high");
   datetime sweepTime = (datetime)ExtractJsonNumber(block, "sweep_time");
   double chochLevel = ExtractJsonNumber(block, "choch_level");
   datetime chochTime = (datetime)ExtractJsonNumber(block, "choch_time");
   double cloudHigh = ExtractJsonNumber(block, "cloud_high");
   double cloudLow = ExtractJsonNumber(block, "cloud_low");
   string cloudT = ExtractJsonString(block, "cloud_t");
   string cloudLo = ExtractJsonString(block, "cloud_lo");
   string cloudHi = ExtractJsonString(block, "cloud_hi");
   double zoneHigh = ExtractJsonNumber(block, "zone_high");
   double zoneLow = ExtractJsonNumber(block, "zone_low");
   double ceTrail = ExtractJsonNumber(block, "ce_trail");
   datetime retestTime = (datetime)ExtractJsonNumber(block, "retest_time");

   ENUM_TIMEFRAMES want = PeriodFromMinutes(periodMin);
   if(want == PERIOD_CURRENT)
     {
      Print("KiarosTickPush: unknown period_minutes for ", id);
      return false;
     }

   long chartId = -1;
   string shotObj = OpenShotChart(want, chartId);
   if(chartId <= 0 || StringLen(shotObj) < 1)
     {
      Print("KiarosTickPush: shot chart open failed");
      return false;
     }
   ChartPinsClearId(chartId);

   fvgStart = SnapBarTime(want, fvgStart);
   fvgEnd = SnapBarTime(want, fvgEnd);
   sweepTime = SnapBarTime(want, sweepTime);
   chochTime = SnapBarTime(want, chochTime);
   retestTime = SnapBarTime(want, retestTime);

   datetime tNow = iTime(_Symbol, want, 0);
   if(tNow == 0) tNow = TimeCurrent();
   datetime tRight = tNow + PeriodSeconds(want) * 4;

   int barsBack = ChartBarsVisible;
   if(barsBack < 40) barsBack = 40;
   if(barsBack > 120) barsBack = 120;
   // Pad a little left of the visible window for early sweep labels.
   barsBack += 8;
   datetime tLeft = iTime(_Symbol, want, barsBack);
   if(tLeft == 0) tLeft = tNow - PeriodSeconds(want) * barsBack;

   datetime cloudLeft = CloudSeriesLeft(cloudT);
   if(cloudLeft > 0 && cloudLeft < tLeft)
      tLeft = cloudLeft - PeriodSeconds(want);
   if(sweepTime > 0 && sweepTime < tLeft) tLeft = sweepTime - PeriodSeconds(want) * 2;
   if(chochTime > 0 && chochTime < tLeft) tLeft = chochTime - PeriodSeconds(want) * 2;
   if(fvgStart > 0 && fvgStart < tLeft) tLeft = fvgStart - PeriodSeconds(want);
   if(retestTime > 0 && retestTime < tLeft) tLeft = retestTime - PeriodSeconds(want);

   color colFvgBorder = C'20,184,166';
   color colFvgFill   = C'13,148,136';
   color colCloudBorder = C'45,212,191';
   color colCloudFill   = C'15,118,110';
   color colSrBorder = C'56,189,248';
   color colSrFill   = C'3,105,161';
   color colLiq = C'245,158,11';
   color colChoch = C'167,139,250';
   color colEntry = C'226,232,240';
   color colSl = C'251,113,133';
   color colTp = C'52,211,153';
   color colRetest = C'163,230,53';

   int cloudSegs = 0;
   if(StringLen(cloudT) > 0 && StringLen(cloudLo) > 0 && StringLen(cloudHi) > 0)
      cloudSegs = DrawCloudBand(chartId, cloudT, cloudLo, cloudHi,
                                colCloudBorder, colCloudFill);
   else if(cloudHigh > 0.0 && cloudLow > 0.0 && cloudHigh > cloudLow)
      DrawZone(chartId, "cloud", tLeft, tRight, cloudHigh, cloudLow,
               colCloudBorder, colCloudFill, "Cloud (flat)");

   if(zoneHigh > 0.0 && zoneLow > 0.0 && zoneHigh > zoneLow)
      DrawZone(chartId, "sr", tLeft, tRight, zoneHigh, zoneLow,
               colSrBorder, colSrFill, "S/R");

   // FVG = 3-candle imbalance box (start → end), not full chart width.
   if(fvgTop > 0.0 && fvgBot > 0.0 && fvgTop > fvgBot)
     {
      datetime fs = fvgStart > 0 ? fvgStart : tLeft;
      datetime fe = fvgEnd;
      if(fe <= fs)
         fe = fs + PeriodSeconds(want) * 3;
      // Light forward extension past the gap (still active zone feel).
      datetime fvgRight = fe + PeriodSeconds(want) * 2;
      if(fvgRight > tRight) fvgRight = tRight;
      DrawZone(chartId, "fvg", fs, fvgRight, fvgTop, fvgBot,
               colFvgBorder, colFvgFill, "FVG");
      // 50% CE midline of the gap.
      double ce = (fvgTop + fvgBot) * 0.5;
      DrawHLine(chartId, "QTP_fvg_ce", fs, fvgRight, ce, colFvgBorder,
                STYLE_DOT, 1);
     }

   datetime sweepFrom = sweepTime > 0 ? sweepTime : tLeft;
   if(sweepLevel > 0.0)
     {
      DrawHLine(chartId, "QTP_sweep", sweepFrom, tRight, sweepLevel, colLiq,
                STYLE_DOT, 2);
      DrawLabel(chartId, "QTP_sweep_lbl", sweepFrom, sweepLevel, "Liquidity",
                colLiq);
     }
   datetime chochFrom = chochTime > 0 ? chochTime : tLeft;
   if(chochLevel > 0.0)
     {
      DrawHLine(chartId, "QTP_choch", chochFrom, tRight, chochLevel, colChoch,
                STYLE_DASH, 2);
      DrawLabel(chartId, "QTP_choch_lbl", chochFrom, chochLevel, "CHoCH",
                colChoch);
     }
   if(ceTrail > 0.0)
     {
      DrawHLine(chartId, "QTP_ce", tLeft, tRight, ceTrail, clrSilver,
                STYLE_DASHDOT, 1);
      DrawLabel(chartId, "QTP_ce_lbl", tLeft, ceTrail, "CE", clrSilver);
     }

   // Sweep marker sits on the wick extreme that grabbed liquidity.
   if(sweepTime > 0)
     {
      double sweepPx = isBuy
                       ? (sweepLow > 0.0 ? sweepLow : sweepLevel)
                       : (sweepHigh > 0.0 ? sweepHigh : sweepLevel);
      if(sweepPx > 0.0)
        {
         DrawArrow(chartId, "QTP_sweep_arr", sweepTime, sweepPx, !isBuy, colLiq);
         DrawLabel(chartId, "QTP_sweep_mk", sweepTime, sweepPx, "Sweep", colLiq,
                   isBuy ? ANCHOR_LEFT_UPPER : ANCHOR_LEFT_LOWER);
        }
     }
   if(chochTime > 0 && chochLevel > 0.0)
     {
      DrawArrow(chartId, "QTP_choch_arr", chochTime, chochLevel, isBuy, colChoch);
      DrawLabel(chartId, "QTP_choch_mk", chochTime, chochLevel, "CHoCH", colChoch,
                isBuy ? ANCHOR_LEFT_LOWER : ANCHOR_LEFT_UPPER);
     }
   if(retestTime > 0 && entry > 0.0)
     {
      DrawArrow(chartId, "QTP_retest", retestTime, entry, isBuy, colRetest);
      DrawLabel(chartId, "QTP_retest_lbl", retestTime, entry, "Entry", colRetest,
                isBuy ? ANCHOR_LEFT_LOWER : ANCHOR_LEFT_UPPER);
     }

   DrawHLine(chartId, "QTP_en", tLeft, tRight, entry, colEntry, STYLE_SOLID, 3);
   DrawLabel(chartId, "QTP_en_lbl", tRight, entry, "Entry", colEntry, ANCHOR_LEFT);
   DrawHLine(chartId, "QTP_sl", tLeft, tRight, stop, colSl, STYLE_DASH, 2);
   DrawLabel(chartId, "QTP_sl_lbl", tRight, stop, "SL", colSl, ANCHOR_LEFT);
   DrawHLine(chartId, "QTP_tp1", tLeft, tRight, tp1, colTp, STYLE_DASH, 2);
   DrawLabel(chartId, "QTP_tp1_lbl", tRight, tp1, "TP1", colTp, ANCHOR_LEFT);
   if(tp2 > 0.0)
     {
      DrawHLine(chartId, "QTP_tp2", tLeft, tRight, tp2, colTp, STYLE_DOT, 2);
      DrawLabel(chartId, "QTP_tp2_lbl", tRight, tp2, "TP2", colTp, ANCHOR_LEFT);
     }
   if(tp3 > 0.0)
     {
      DrawHLine(chartId, "QTP_tp3", tLeft, tRight, tp3, colTp, STYLE_DOT, 2);
      DrawLabel(chartId, "QTP_tp3_lbl", tRight, tp3, "TP3", colTp, ANCHOR_LEFT);
     }

   // Y-zoom only on the core setup — TP2/TP3/cloud extremes stretch the frame.
   double prices[];
   ArrayResize(prices, 0);
   int n = 0;
   double seed[];
   ArrayResize(seed, 16);
   int sn = 0;
   seed[sn++] = entry;
   seed[sn++] = stop;
   seed[sn++] = tp1;
   if(fvgTop > 0.0) seed[sn++] = fvgTop;
   if(fvgBot > 0.0) seed[sn++] = fvgBot;
   if(sweepLevel > 0.0) seed[sn++] = sweepLevel;
   if(sweepLow > 0.0) seed[sn++] = sweepLow;
   if(sweepHigh > 0.0) seed[sn++] = sweepHigh;
   if(chochLevel > 0.0) seed[sn++] = chochLevel;
   if(zoneHigh > 0.0) seed[sn++] = zoneHigh;
   if(zoneLow > 0.0) seed[sn++] = zoneLow;
   if(ceTrail > 0.0) seed[sn++] = ceTrail;
   // Flat cloud snapshot only (not the full series range).
   if(cloudSegs <= 0)
     {
      if(cloudHigh > 0.0) seed[sn++] = cloudHigh;
      if(cloudLow > 0.0) seed[sn++] = cloudLow;
     }
   ArrayResize(prices, sn);
   for(int i = 0; i < sn; i++) prices[i] = seed[i];
   n = sn;

   ZoomToSetup(chartId, want, prices, n);
   ChartSetInteger(chartId, CHART_SCALE, ChartScale);
   ChartNavigate(chartId, CHART_END, 0);
   ChartRedraw(chartId);
   Sleep(700);

   string fileName = "qtp_chart_" + id + ".png";
   // Full terminal-style frame — upload as-is.
   int w = ChartWidth;
   if(w < 800) w = 1280;
   if(w > 1920) w = 1920;
   int h = ChartHeight;
   if(h < 480) h = 720;
   if(h > 1080) h = 1080;
   bool shot = ChartScreenShot(chartId, fileName, w, h, ALIGN_RIGHT);
   CloseShotChart(shotObj, chartId);
   if(!shot)
     {
      Print("KiarosTickPush: ChartScreenShot failed ", GetLastError());
      chartFails++;
      return false;
     }

   int handle = FileOpen(fileName, FILE_READ|FILE_BIN);
   if(handle == INVALID_HANDLE)
     {
      chartFails++;
      return false;
     }
   int size = (int)FileSize(handle);
   if(size <= 0)
     {
      FileClose(handle);
      FileDelete(fileName);
      chartFails++;
      return false;
     }
   uchar data[];
   ArrayResize(data, size);
   if(FileReadArray(handle, data, 0, size) != size)
     {
      FileClose(handle);
      FileDelete(fileName);
      chartFails++;
      return false;
     }
   FileClose(handle);
   FileDelete(fileName);

   uchar key[];
   uchar encoded[];
   if(!CryptEncode(CRYPT_BASE64, data, key, encoded))
     {
      chartFails++;
      return false;
     }
   string b64 = CharArrayToString(encoded, 0, WHOLE_ARRAY, CP_UTF8);
   string kind = ExtractJsonString(block, "kind");
   if(StringLen(kind) < 3) kind = "setup";
   string body = "{\"signal_id\":\"" + id +
                 "\",\"kind\":\"" + kind +
                 "\",\"tight_frame\":false,\"image_base64\":\"" + b64 + "\"}";
   string resp = "";
   lastChartHttp = HttpPost(ChartUploadUrl, body, resp, 30000);
   if(lastChartHttp == 200)
     {
      chartUploadsOk++;
      lastChartStatus = "uploaded " + id;
      return true;
     }
   chartFails++;
   lastChartStatus = "fail " + id;
   Print("KiarosTickPush: chart upload HTTP ", lastChartHttp, " ", resp);
   return false;
  }

void MaybeUploadPendingCharts()
  {
   if(!UploadPendingCharts && !UploadOutcomeCharts) return;
   if(StringLen(ChartPendingUrl) < 8 || StringLen(ChartUploadUrl) < 8) return;
   datetime now = TimeCurrent();
   if(lastChartPoll > 0 && (now - lastChartPoll) < ChartPollSec) return;
   lastChartPoll = now;

   if(UploadOutcomeCharts)
     {
      string url = ChartPendingUrl + "?symbol=" + AppSymbol + "&kind=outcome&limit=3";
      string resp = "";
      int status = HttpGet(url, resp);
      if(status == 200)
        {
         int pos = 0;
         int processed = 0;
         while(processed < 3)
           {
            int idPos = StringFind(resp, "\"id\":\"", pos);
            if(idPos < 0) break;
            string block = ExtractJsonObjectFromId(resp, idPos);
            if(StringLen(block) < 8) break;
            ProcessOnePending(block);
            processed++;
            pos = idPos + StringLen(block);
           }
         if(processed == 0)
            lastChartStatus = "no pending outcome";
        }
      else if(status == -1)
         Print("KiarosTickPush: outcome pending WebRequest err ", GetLastError());
      else
         lastChartStatus = StringFormat("outcome poll HTTP %d", status);
     }

   if(UploadPendingCharts)
     {
      string url = ChartPendingUrl + "?symbol=" + AppSymbol + "&limit=3";
      string resp = "";
      int status = HttpGet(url, resp);
      if(status != 200)
        {
         lastChartStatus = StringFormat("poll HTTP %d", status);
         if(status == -1)
            Print("KiarosTickPush: pending chart WebRequest err ", GetLastError());
         return;
        }

      int pos = 0;
      int processed = 0;
      while(processed < 3)
        {
         int idPos = StringFind(resp, "\"id\":\"", pos);
         if(idPos < 0) break;
         string block = ExtractJsonObjectFromId(resp, idPos);
         if(StringLen(block) < 8) break;
         ProcessOnePending(block);
         processed++;
         pos = idPos + StringLen(block);
        }
      if(processed == 0)
         lastChartStatus = "no pending";
     }
  }

int OnInit()
  {
   if(StringLen(WebhookSecret) < 8)
     {
      Print("KiarosTickPush: set WebhookSecret in EA inputs before connecting.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(!KTelegramReady())
      Print("KiarosTickPush: Telegram inputs empty — Vercel backup still settles SL/TP.");
   BackfillClosedM1();
   UpdateStatusComment();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ChartPinsClear();
   Comment("");
  }

bool JsonHasTrue(const string json, const string key)
  {
   return StringFind(json, "\"" + key + "\":true") >= 0;
  }

bool JsonFieldPresent(const string json, const string key)
  {
   string needle = "\"" + key + "\":\"";
   return StringFind(json, needle) >= 0;
  }

void RefreshOpenTrades()
  {
   if(StringLen(OpenApiUrl) < 8 || StringLen(WebhookSecret) < 8) return;
   datetime now = TimeCurrent();
   if(lastOpenPoll > 0 && (now - lastOpenPoll) < 1) return;
   lastOpenPoll = now;
   string resp = "";
   int status = HttpGet(OpenApiUrl + "?symbol=" + AppSymbol, resp);
   if(status != 200) return;
   ArrayResize(openTrades, 0);
   openCount = 0;
   int pos = 0;
   while(true)
     {
      int idPos = StringFind(resp, "\"id\":\"", pos);
      if(idPos < 0) break;
      string block = ExtractJsonObjectFromId(resp, idPos);
      if(StringLen(block) < 8) break;
      int n = ArraySize(openTrades);
      ArrayResize(openTrades, n + 1);
      openTrades[n].id = ExtractJsonString(block, "id");
      openTrades[n].timeframe = ExtractJsonString(block, "timeframe");
      openTrades[n].direction = ExtractJsonString(block, "direction");
      openTrades[n].status = ExtractJsonString(block, "status");
      openTrades[n].entry = ExtractJsonNumber(block, "entry");
      openTrades[n].stop = ExtractJsonNumber(block, "stop_loss");
      openTrades[n].tp1 = ExtractJsonNumber(block, "take_profit_1");
      if(openTrades[n].tp1 <= 0.0)
         openTrades[n].tp1 = ExtractJsonNumber(block, "take_profit");
      openTrades[n].tp2 = ExtractJsonNumber(block, "take_profit_2");
      openTrades[n].tp3 = ExtractJsonNumber(block, "take_profit_3");
      openTrades[n].hit1 = openTrades[n].status == "tp1_hit" ||
                           openTrades[n].status == "tp2_hit" ||
                           JsonFieldPresent(block, "tp1_hit_at");
      openTrades[n].hit2 = openTrades[n].status == "tp2_hit" ||
                           JsonFieldPresent(block, "tp2_hit_at");
      pos = idPos + StringLen(block);
     }
   openCount = ArraySize(openTrades);
  }

bool LocalOutcomeHit(const OpenTrade &trade, const double bid, const double ask)
  {
   bool isLong = trade.direction != "short";
   double price = isLong ? bid : ask;
   bool banked = trade.hit1 || trade.hit2 || trade.status == "tp1_hit" || trade.status == "tp2_hit";
   double activeStop = banked ? trade.entry : trade.stop;
   if(isLong)
     {
      if(price <= activeStop) return true;
      if(!trade.hit1 && trade.tp1 > 0.0 && price >= trade.tp1) return true;
      if(trade.hit1 && !trade.hit2 && trade.tp2 > 0.0 && price >= trade.tp2) return true;
      if(trade.hit2 && trade.tp3 > 0.0 && price >= trade.tp3) return true;
     }
   else
     {
      if(price >= activeStop) return true;
      if(!trade.hit1 && trade.tp1 > 0.0 && price <= trade.tp1) return true;
      if(trade.hit1 && !trade.hit2 && trade.tp2 > 0.0 && price <= trade.tp2) return true;
      if(trade.hit2 && trade.tp3 > 0.0 && price <= trade.tp3) return true;
     }
   return false;
  }

string ExtractJsonArray(const string json, const string key)
  {
   string needle = "\"" + key + "\":[";
   int start = StringFind(json, needle);
   if(start < 0) return "";
   start += StringLen(needle);
   int end = StringFind(json, "]", start);
   if(end < 0) return "";
   return StringSubstr(json, start, end - start);
  }

void DropOpenTrade(const int idx)
  {
   int n = ArraySize(openTrades);
   if(idx < 0 || idx >= n) return;
   for(int j = idx; j < n - 1; j++)
      openTrades[j] = openTrades[j + 1];
   ArrayResize(openTrades, n - 1);
   openCount = ArraySize(openTrades);
  }

void SendClaimedAlerts(const OpenTrade &trade, const string resp)
  {
   string alerts = ExtractJsonArray(resp, "alerts");
   string names[6];
   names[0] = "tp1_hit";
   names[1] = "tp2_hit";
   names[2] = "tp3_hit";
   names[3] = "tp_hit";
   names[4] = "sl_hit";
   names[5] = "be_hit";
   for(int i = 0; i < 6; i++)
     {
      if(StringFind(alerts, "\"" + names[i] + "\"") >= 0)
         KSendTelegramText(KFormatOutcomeAlert(AppSymbol, trade.timeframe, trade.direction,
                                              trade.entry, trade.stop, trade.tp1, trade.tp2,
                                              trade.tp3, names[i]));
     }
  }

void CheckLocalOutcomes(const double bid, const double ask)
  {
   if(!KTelegramReady()) return;
   RefreshOpenTrades();
   for(int i = 0; i < ArraySize(openTrades); i++)
     {
      if(!LocalOutcomeHit(openTrades[i], bid, ask)) continue;
      string body = StringFormat(
         "{\"id\":\"%s\",\"bid\":%.5f,\"ask\":%.5f,\"time\":%d}",
         openTrades[i].id, bid, ask, (int)TimeCurrent());
      string resp = "";
      int status = HttpPost(OutcomeApiUrl, body, resp, 8000);
      if(status == 200 && JsonHasTrue(resp, "claimed"))
        {
         SendClaimedAlerts(openTrades[i], resp);
         string nextStatus = ExtractJsonString(resp, "status");
         if(StringLen(nextStatus) > 0) openTrades[i].status = nextStatus;
         openTrades[i].hit1 = openTrades[i].status == "tp1_hit" ||
                              openTrades[i].status == "tp2_hit";
         openTrades[i].hit2 = openTrades[i].status == "tp2_hit";
         if(JsonHasTrue(resp, "closed"))
           {
            DropOpenTrade(i);
            i--;
           }
         lastOpenPoll = 0;
        }
     }
  }

void OnTick()
  {
   ticksSeen++;
   double liveBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double liveAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(liveBid > 0.0 && liveAsk >= liveBid)
      CheckLocalOutcomes(liveBid, liveAsk);
   MaybePushClosedM1();
   MaybeUploadPendingCharts();

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0 || ask < bid)
      return;
   double mid = (bid + ask) * 0.5;
   ulong nowTick = GetTickCount64();
   ulong backoffMs = tickFailCount > 0 ? (ulong)MathMin(10000, 1000 * MathPow(2, tickFailCount)) : (ulong)MinIntervalMs;
   bool dueToSend = (nowTick - lastSentTick >= backoffMs)
                    && (MinPriceMove <= 0.0 || MathAbs(mid - lastSentMid) >= MinPriceMove);

   if(dueToSend)
     {
      lastSentTick = nowTick;
      string body = StringFormat(
         "{\"symbol\":\"%s\",\"bid\":%.5f,\"ask\":%.5f,\"mid\":%.5f,\"price\":%.5f,\"time\":%d}",
         AppSymbol, bid, ask, mid, mid, (int)TimeCurrent());

      string resp = "";
      lastStatus = HttpPost(ApiUrl, body, resp, 15000);

      if(lastStatus == -1)
        {
         sendsFailed++;
         tickFailCount = MathMin(tickFailCount + 1, 5);
         Print("KiarosTickPush: tick WebRequest failed, error ", GetLastError());
        }
      else if(lastStatus != 200)
        {
         sendsFailed++;
         tickFailCount = MathMin(tickFailCount + 1, 5);
         Print("KiarosTickPush: tick API HTTP ", lastStatus);
        }
      else
        {
         sendsOk++;
         tickFailCount = 0;
         lastSentMid  = mid;
        }
     }
   UpdateStatusComment();
  }
//+------------------------------------------------------------------+
