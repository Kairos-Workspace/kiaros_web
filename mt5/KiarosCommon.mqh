//+------------------------------------------------------------------+
//| KiarosCommon.mqh                                                  |
//| Shared plumbing for the Kiaros strategy EAs (MSNR, S/R limit,    |
//| ICT FVG): inputs, HTTP publish, chart screenshot upload, pins,   |
//| Wilder ATR, H4 EMA9/21 bias, pivots, R targets and the closed-bar |
//| OnTick loop. Strategy EAs only implement KDetect().              |
//|                                                                    |
//| Before #include, the EA must #define:                              |
//|   KIAROS_EA        "KiarosMSNR"   (log prefix / comment)           |
//|   KIAROS_LANE      "msnr"         (signals.timeframe)              |
//|   KIAROS_STRATEGY  "msnr"         (indicators.strategy)            |
//|   KIAROS_TAG       "MSNR"         (pin text: BUY MSNR / SELL MSNR) |
//| and after it implement: bool KDetect(const int shift, KSetup &s)   |
//+------------------------------------------------------------------+
#property strict

input string AppSymbol       = "XAUUSD";
input string SignalApiUrl    = "https://kairos-fx-ai.vercel.app/api/mt5/signal";
input string ChartApiUrl     = "https://kairos-fx-ai.vercel.app/api/mt5/chart";
input string WebhookSecret   = ""; // Set MT5_WEBHOOK_SECRET from Vercel in EA inputs.
#include "KiarosTelegram.mqh"
input ENUM_TIMEFRAMES SignalPeriod = PERIOD_H1; // Entry TF
input ENUM_TIMEFRAMES BiasPeriod   = PERIOD_H4; // HTF bias TF (EMA9 vs EMA21)
input bool   UploadChartShot = true;
input int    ChartWidth      = 1280;
input int    ChartHeight     = 720;
input bool   ShowSignalPins  = true;
input int    HistoryPinBars  = 300;  // pin past setups on chart (never push)
input int    Confidence      = 75;
input int    MinBars         = 60;

struct KSetup
  {
   string   direction;      // "long" | "short"
   double   entry;
   double   stop;
   double   tp1;
   double   tp2;
   double   tp3;
   double   atr;
   int      bias;           // +1 up, -1 down, 0 flat/unknown
   double   zoneLow;        // optional zone lines (0 = none)
   double   zoneHigh;
   datetime zoneTime;
   string   indicatorsJson; // strategy-specific JSON members, no braces
   string   rationale;
  };

// Implemented by the strategy EA.
bool KDetect(const int shift, KSetup &setup);

datetime kLastEvaluatedBar = 0;
bool     kHistoryDone = false;
long     kSignalsOk = 0;
long     kSignalsFail = 0;
long     kSignalsSkip = 0;
string   kLastStatus = "idle";
int      kEma9Bias = INVALID_HANDLE;
int      kEma21Bias = INVALID_HANDLE;

//--- small helpers --------------------------------------------------
void KSetupReset(KSetup &s)
  {
   s.direction = ""; s.entry = 0; s.stop = 0; s.tp1 = 0; s.tp2 = 0; s.tp3 = 0;
   s.atr = 0; s.bias = 0; s.zoneLow = 0; s.zoneHigh = 0; s.zoneTime = 0;
   s.indicatorsJson = ""; s.rationale = "";
  }

bool KCopy1(const int handle, const int buffer, const int shift, double &out)
  {
   double buf[];
   if(CopyBuffer(handle, buffer, shift, 1, buf) != 1) return false;
   out = buf[0];
   return true;
  }

string KBool(const bool v) { return v ? "true" : "false"; }
string KMs(const datetime t) { return IntegerToString((long)t * 1000); }
string KBiasStr(const int bias) { return bias > 0 ? "up" : (bias < 0 ? "down" : "neutral"); }

//--- market math ----------------------------------------------------
// Wilder ATR at the LAST bar of `rates` (ascending), seeded exactly like
// signals/analysis/indicators.py:atr. Returns 0 when there are too few bars.
double KWilderAtr(const MqlRates &rates[], const int n, const int period)
  {
   if(n < period + 1) return 0.0;
   double sum = 0.0;
   for(int i = 1; i <= period; i++)
      sum += MathMax(rates[i].high - rates[i].low,
                     MathMax(MathAbs(rates[i].high - rates[i - 1].close),
                             MathAbs(rates[i].low - rates[i - 1].close)));
   double prev = sum / period;
   for(int i = period + 1; i < n; i++)
     {
      double tr = MathMax(rates[i].high - rates[i].low,
                          MathMax(MathAbs(rates[i].high - rates[i - 1].close),
                                  MathAbs(rates[i].low - rates[i - 1].close)));
      prev = (prev * (period - 1) + tr) / period;
     }
   return prev;
  }

// EMA9 vs EMA21 on the last BiasPeriod bar fully closed by the signal bar's close.
int KHtfBiasAt(const int shift)
  {
   datetime t = iTime(_Symbol, SignalPeriod, shift);
   if(t <= 0) return 0;
   datetime sigClose = t + (datetime)PeriodSeconds(SignalPeriod);
   int h = iBarShift(_Symbol, BiasPeriod, sigClose - 1, true);
   if(h < 0) return 0;
   datetime hOpen = iTime(_Symbol, BiasPeriod, h);
   if(hOpen > 0 && hOpen + (datetime)PeriodSeconds(BiasPeriod) > sigClose)
      h += 1;
   double e9, e21;
   if(!KCopy1(kEma9Bias, 0, h, e9)) return 0;
   if(!KCopy1(kEma21Bias, 0, h, e21)) return 0;
   if(e9 > e21) return 1;
   if(e9 < e21) return -1;
   return 0;
  }

// Same definition as signals/strategies/ict_smc/detector.py pivot_lows/highs.
int KPivotLows(const MqlRates &rates[], const int n, const int left, const int right, int &idxs[])
  {
   ArrayResize(idxs, n);
   int count = 0;
   for(int i = left; i < n - right; i++)
     {
      bool ok = true;
      for(int j = i - left; j < i && ok; j++)   if(!(rates[i].low < rates[j].low))  ok = false;
      for(int j = i + 1; j <= i + right && ok; j++) if(!(rates[i].low <= rates[j].low)) ok = false;
      if(ok) idxs[count++] = i;
     }
   ArrayResize(idxs, count);
   return count;
  }

int KPivotHighs(const MqlRates &rates[], const int n, const int left, const int right, int &idxs[])
  {
   ArrayResize(idxs, n);
   int count = 0;
   for(int i = left; i < n - right; i++)
     {
      bool ok = true;
      for(int j = i - left; j < i && ok; j++)   if(!(rates[i].high > rates[j].high))  ok = false;
      for(int j = i + 1; j <= i + right && ok; j++) if(!(rates[i].high >= rates[j].high)) ok = false;
      if(ok) idxs[count++] = i;
     }
   ArrayResize(idxs, count);
   return count;
  }

void KFillRTargets(KSetup &s)
  {
   double risk = MathAbs(s.entry - s.stop);
   double sign = (s.direction == "long") ? 1.0 : -1.0;
   s.tp1 = s.entry + sign * 1.0 * risk;
   s.tp2 = s.entry + sign * 2.0 * risk;
   s.tp3 = s.entry + sign * 3.0 * risk;
  }

bool KRiskOk(const double entry, const double stop, const double atr, const double maxStopAtr)
  {
   if(atr <= 0.0) return false;
   return MathAbs(entry - stop) / atr <= maxStopAtr;
  }

//--- chart pins -----------------------------------------------------
void KPinsClear()
  {
   for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
     {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "QS_") == 0) ObjectDelete(0, name);
     }
  }

void KLevelLine(const string name, const datetime t0, const datetime t1,
                const double price, const color clr, const int style, const int width)
  {
   ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_TREND, 0, t0, price, t1, price)) return;
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
  }

void KPinSignal(const KSetup &s, const int shift, const bool withLevels)
  {
   if(!ShowSignalPins || shift < 1) return;
   datetime t = iTime(_Symbol, SignalPeriod, shift);
   if(t == 0) return;
   double low = iLow(_Symbol, SignalPeriod, shift);
   double high = iHigh(_Symbol, SignalPeriod, shift);
   bool isBuy = (s.direction == "long");
   color clr = isBuy ? clrLime : clrRed;
   datetime tEnd = t + (datetime)(PeriodSeconds(SignalPeriod) * 8);
   string id = "QS_" + IntegerToString((long)t) + (isBuy ? "_B" : "_S");

   string arrow = id + "_arr";
   ObjectDelete(0, arrow);
   if(ObjectCreate(0, arrow, isBuy ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, 0, t, isBuy ? low : high))
     {
      ObjectSetInteger(0, arrow, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, arrow, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, arrow, OBJPROP_SELECTABLE, false);
     }
   string tag = id + "_tag";
   ObjectDelete(0, tag);
   double tagPrice = isBuy ? (low - (high - low) * 0.15 - 0.5) : (high + (high - low) * 0.15 + 0.5);
   if(ObjectCreate(0, tag, OBJ_TEXT, 0, t, tagPrice))
     {
      ObjectSetString(0, tag, OBJPROP_TEXT, (isBuy ? "BUY " : "SELL ") + KIAROS_TAG);
      ObjectSetInteger(0, tag, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, tag, OBJPROP_FONTSIZE, 9);
      ObjectSetString(0, tag, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, tag, OBJPROP_ANCHOR, isBuy ? ANCHOR_UPPER : ANCHOR_LOWER);
      ObjectSetInteger(0, tag, OBJPROP_SELECTABLE, false);
     }
   if(withLevels)
     {
      if(s.zoneHigh > 0 && s.zoneLow > 0)
        {
         datetime zt = s.zoneTime > 0 ? s.zoneTime : t;
         KLevelLine(id + "_zh", zt, tEnd, s.zoneHigh, clrGold, STYLE_DOT, 1);
         KLevelLine(id + "_zl", zt, tEnd, s.zoneLow, clrGold, STYLE_DOT, 1);
        }
      KLevelLine(id + "_en", t, tEnd, s.entry, clrDodgerBlue, STYLE_SOLID, 2);
      KLevelLine(id + "_sl", t, tEnd, s.stop, clrOrangeRed, STYLE_DASH, 1);
      KLevelLine(id + "_tp", t, tEnd, s.tp1, clrMediumSeaGreen, STYLE_DASH, 1);
     }
   ChartRedraw(0);
  }

//--- HTTP -----------------------------------------------------------
int KHttpPost(const string url, const string body, string &responseBody)
  {
   char post[];
   char result[];
   string resultHeaders;
   StringToCharArray(body, post, 0, StringLen(body));
   string headers = "Content-Type: application/json\r\nAuthorization: Bearer " + WebhookSecret + "\r\n";
   int status = WebRequest("POST", url, headers, 30000, post, result, resultHeaders);
   responseBody = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   return status;
  }

string KExtractJsonString(const string json, const string key)
  {
   string needle = "\"" + key + "\":\"";
   int p = StringFind(json, needle);
   if(p < 0) return "";
   p += StringLen(needle);
   int end = StringFind(json, "\"", p);
   if(end < 0) return "";
   return StringSubstr(json, p, end - p);
  }

bool KUploadSetupChart(const string signalId)
  {
   if(!UploadChartShot) return true;
   if(StringLen(ChartApiUrl) < 8 || StringLen(signalId) < 8) return false;
   ChartRedraw(0);
   Sleep(250);
   string fileName = "qs_chart_" + signalId + ".png";
   int w = ChartWidth > 640 ? ChartWidth : 1280;
   int h = ChartHeight > 360 ? ChartHeight : 720;
   if(!ChartScreenShot(0, fileName, w, h, ALIGN_RIGHT))
     {
      Print(KIAROS_EA, ": ChartScreenShot failed ", GetLastError());
      return false;
     }
   int handle = FileOpen(fileName, FILE_READ|FILE_BIN);
   if(handle == INVALID_HANDLE)
     {
      Print(KIAROS_EA, ": open screenshot failed ", GetLastError());
      return false;
     }
   int size = (int)FileSize(handle);
   uchar data[];
   bool ok = size > 0 && ArrayResize(data, size) == size && FileReadArray(handle, data, 0, size) == size;
   FileClose(handle);
   FileDelete(fileName);
   if(!ok) { Print(KIAROS_EA, ": read screenshot failed ", GetLastError()); return false; }
   uchar key[];
   uchar encoded[];
   if(!CryptEncode(CRYPT_BASE64, data, key, encoded))
     {
      Print(KIAROS_EA, ": base64 encode failed ", GetLastError());
      return false;
     }
   string body = "{\"signal_id\":\"" + signalId + "\",\"kind\":\"setup\",\"image_base64\":\"" +
                 CharArrayToString(encoded, 0, WHOLE_ARRAY, CP_UTF8) + "\"}";
   string resp = "";
   int status = KHttpPost(ChartApiUrl, body, resp);
   if(status == 200) { Print(KIAROS_EA, ": chart uploaded for ", signalId); return true; }
   Print(KIAROS_EA, ": chart upload HTTP ", status, " ", resp);
   return false;
  }

// 1 = published, 0 = server already has an open signal on this lane (done), -1 = failed (retry).
int KPublish(const KSetup &s, const int shift)
  {
   if(StringLen(WebhookSecret) < 8) { kLastStatus = "set WebhookSecret"; return -1; }
   datetime barTime = iTime(_Symbol, SignalPeriod, shift);
   string members = StringLen(s.indicatorsJson) > 0 ? s.indicatorsJson + "," : "";
   string body = StringFormat(
      "{\"symbol\":\"%s\",\"timeframe\":\"%s\",\"direction\":\"%s\","
      "\"entry\":%.5f,\"stop_loss\":%.5f,\"take_profit\":%.5f,"
      "\"take_profit_2\":%.5f,\"take_profit_3\":%.5f,\"confidence\":%d,"
      "\"rationale\":\"%s\",\"bar_time\":%d,"
      "\"indicators\":{\"strategy\":\"%s\",%s\"atr\":%.5f,\"htf_trend\":\"%s\","
      "\"source\":\"mt5_ea\",\"doctrine\":\"taught_mtf\"}}",
      AppSymbol, KIAROS_LANE, s.direction, s.entry, s.stop, s.tp1, s.tp2, s.tp3,
      Confidence, s.rationale, (int)barTime, KIAROS_STRATEGY, members, s.atr,
      KBiasStr(s.bias));
   string resp = "";
   int http = KHttpPost(SignalApiUrl, body, resp);
   if(http == 200)
     {
      kSignalsOk++;
      kLastStatus = "published " + KIAROS_STRATEGY + " " + s.direction;
      string signalId = KExtractJsonString(resp, "id");
      if(KSendTelegramText(KFormatSetupAlert(AppSymbol, KIAROS_LANE, s.direction,
                                            s.entry, s.stop, s.tp1, s.tp2, s.tp3)))
         kLastStatus += " +tg";
      if(StringLen(signalId) > 0)
         kLastStatus += KUploadSetupChart(signalId) ? " +chart" : " (chart fail)";
      Print(KIAROS_EA, ": ", kLastStatus);
      return 1;
     }
   if(http == 409)
     {
      kSignalsSkip++;
      kLastStatus = "skip: open signal exists";
      Print(KIAROS_EA, ": ", kLastStatus);
      return 0;
     }
   kSignalsFail++;
   kLastStatus = http == -1 ? StringFormat("WebRequest err %d", GetLastError())
                            : StringFormat("HTTP %d %s", http, StringSubstr(resp, 0, 160));
   Print(KIAROS_EA, ": ", kLastStatus);
   return -1;
  }

//--- lifecycle ------------------------------------------------------
void KUpdateComment()
  {
   Comment(StringFormat("%s | lane:%s | ok:%d fail:%d skip:%d | %s | last:%s",
                        KIAROS_EA, KIAROS_LANE, kSignalsOk, kSignalsFail, kSignalsSkip,
                        kLastStatus, TimeToString(kLastEvaluatedBar, TIME_DATE|TIME_MINUTES)));
  }

void KBackfillHistoryPins()
  {
   if(!ShowSignalPins || HistoryPinBars <= 0) return;
   int maxShift = (int)MathMin(HistoryPinBars, Bars(_Symbol, SignalPeriod) - MinBars - 5);
   int pinned = 0;
   for(int s = maxShift; s >= 1; s--)
     {
      KSetup setup;
      KSetupReset(setup);
      if(!KDetect(s, setup)) continue;
      KPinSignal(setup, s, false);
      pinned++;
     }
   kLastStatus = StringFormat("history pins:%d (no push)", pinned);
   Print(KIAROS_EA, ": ", kLastStatus);
   ChartRedraw(0);
  }

int KOnInit()
  {
   if(StringLen(WebhookSecret) < 8)
     {
      Print(KIAROS_EA, ": set WebhookSecret in EA inputs before connecting.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(!KTelegramReady())
      Print(KIAROS_EA, ": Telegram inputs empty — setup text will wait for the chart photo.");
   if(PeriodSeconds(BiasPeriod) <= PeriodSeconds(SignalPeriod))
     {
      Print(KIAROS_EA, ": BiasPeriod must be higher than SignalPeriod");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(_Symbol != AppSymbol && StringFind(_Symbol, "XAU") < 0 && StringFind(_Symbol, "GOLD") < 0)
      Print(KIAROS_EA, ": attach on XAU/GOLD chart (AppSymbol=", AppSymbol, ")");
   kEma9Bias = iMA(_Symbol, BiasPeriod, 9, 0, MODE_EMA, PRICE_CLOSE);
   kEma21Bias = iMA(_Symbol, BiasPeriod, 21, 0, MODE_EMA, PRICE_CLOSE);
   if(kEma9Bias == INVALID_HANDLE || kEma21Bias == INVALID_HANDLE)
     {
      Print(KIAROS_EA, ": indicator init failed");
      return INIT_FAILED;
     }
   KUpdateComment();
   return INIT_SUCCEEDED;
  }

void KOnDeinit()
  {
   KPinsClear();
   IndicatorRelease(kEma9Bias);
   IndicatorRelease(kEma21Bias);
   Comment("");
  }

void KOnTick()
  {
   if(Bars(_Symbol, SignalPeriod) < MinBars + 5) return;
   if(Bars(_Symbol, BiasPeriod) < 30) return;
   if(!kHistoryDone)
     {
      KBackfillHistoryPins();
      kLastEvaluatedBar = iTime(_Symbol, SignalPeriod, 1);
      kHistoryDone = true;
      KUpdateComment();
      return;
     }
   datetime barTime = iTime(_Symbol, SignalPeriod, 1);
   if(barTime == 0 || barTime == kLastEvaluatedBar) return;

   static datetime failedBar = 0;
   static ulong    lastRetryTick = 0;
   if(barTime == failedBar && GetTickCount64() - lastRetryTick < 15000) return;

   KSetup setup;
   KSetupReset(setup);
   if(KDetect(1, setup))
     {
      KPinSignal(setup, 1, true);
      if(KPublish(setup, 1) >= 0)
        {
         kLastEvaluatedBar = barTime;
         failedBar = 0;
        }
      else
        {
         failedBar = barTime;
         lastRetryTick = GetTickCount64();
         Print(KIAROS_EA, ": publish failed for bar ", TimeToString(barTime), ", retrying in 15s");
        }
     }
   else
     {
      kLastEvaluatedBar = barTime;
      failedBar = 0;
      kLastStatus = "no setup (bias " + KBiasStr(KHtfBiasAt(1)) + ")";
     }
   KUpdateComment();
  }
//+------------------------------------------------------------------+
