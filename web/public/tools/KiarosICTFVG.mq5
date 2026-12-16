//+------------------------------------------------------------------+
//| KiarosICTFVG.mq5                                                  |
//| ICT FVG on XAUUSD — live publish, no AI gate.                    |
//| Port of the CLASSIC tier of signals/strategies/ict_fvg/detector.py|
//| moved from 1m/5m to H1 (low-TF costs made it lose; see            |
//| docs/ict-fvg-backtest-results.md):                                |
//|   1. Liquidity sweep of the latest swing (pivot 2), wick >= 0.1 ATR|
//|      past it and close back inside                                 |
//|   2. CHoCH: a close beyond the opposite swing within 20 bars       |
//|   3. Unfilled FVG from the CHoCH displacement (else nearest one)   |
//|   4. Fires on the bar that FIRST retests that FVG                  |
//| Dropped vs Python: the sweep+CHoCH-without-FVG and sweep-reclaim   |
//| fallbacks (SMC already covers sweep+CHoCH). H4 EMA9/21 opposite =  |
//| skip. Stop = sweep extreme -/+ 0.25 ATR (0.15..4 ATR); TP 1R/2R/3R.|
//|                                                                    |
//| Needs KiarosCommon.mqh in the same folder.                         |
//+------------------------------------------------------------------+
#property copyright "Kiaros"
#property version   "1.00"

#define KIAROS_EA       "KiarosICTFVG"
#define KIAROS_LANE     "ict_fvg"
#define KIAROS_STRATEGY "ict_fvg"
#define KIAROS_TAG      "ICT"
#include "KiarosCommon.mqh"

input int    StructureLookback   = 80;
input int    PivotLeft           = 2;
input int    PivotRight          = 2;
input int    SweepLookback       = 30;
input int    ChochLookback       = 20;
input int    MaxBarsSinceChoch   = 20;
input double MinSweepAtrFraction = 0.10;
input double StopAtrBuffer       = 0.25;
input double MinStopAtr          = 0.15;
input double MaxStopAtr          = 4.0;
input int    ChochFvgNearBars    = 2;

// ict_smc._recent_pivot_level: newest pivot strictly before `before`.
bool RecentPivot(const int &idxs[], const int count, const int before, int &idx)
  {
   for(int k = count - 1; k >= 0; k--)
      if(idxs[k] < before) { idx = idxs[k]; return true; }
   return false;
  }

// Pick the unfilled FVG in [start, last]: prefer |i - choch| <= near, rank by
// (|i - choch|, |mid - price|), first on ties (ict_fvg._select_*_fvg).
bool SelectFvg(const MqlRates &r[], const int start, const int last, const int choch,
               const double price, const bool bullish, int &fvgI, double &bottom, double &top)
  {
   int    bestI = -1;
   bool   bestNear = false;
   double bestB = 0, bestT = 0;
   for(int i = MathMax(start, 2); i <= last; i++)
     {
      double b, t;
      if(bullish) { b = r[i - 2].high; t = r[i].low; }
      else        { b = r[i].high;     t = r[i - 2].low; }
      if(!(b < t)) continue;
      bool filled = false;
      for(int j = i + 1; j <= last && !filled; j++)
         filled = bullish ? (r[j].low <= b) : (r[j].high >= t);
      if(filled) continue;
      bool near = MathAbs(i - choch) <= ChochFvgNearBars;
      if(bestI >= 0)
        {
         if(bestNear && !near) continue;
         if(near == bestNear)
           {
            int dI = MathAbs(i - choch), dBest = MathAbs(bestI - choch);
            if(dI > dBest) continue;
            if(dI == dBest && MathAbs((b + t) / 2.0 - price) >= MathAbs((bestB + bestT) / 2.0 - price)) continue;
           }
        }
      bestI = i; bestNear = near; bestB = b; bestT = t;
     }
   if(bestI < 0) return false;
   fvgI = bestI; bottom = bestB; top = bestT;
   return true;
  }

bool Candidate(const MqlRates &r[], const int n, const int &lows[], const int nl,
               const int &highs[], const int nh, const double atr, const int bias,
               const bool isLong, KSetup &s)
  {
   int lastI = n - 1;
   double entry = r[lastI].close;
   int sweepStart = (int)MathMax(0, n - SweepLookback);
   for(int sw = n - 2; sw >= sweepStart; sw--)
     {
      int pIdx;
      bool havePivot = isLong ? RecentPivot(lows, nl, sw, pIdx) : RecentPivot(highs, nh, sw, pIdx);
      if(!havePivot) continue;
      double level = isLong ? r[pIdx].low : r[pIdx].high;
      MqlRates bar = r[sw];
      if(isLong)
        {
         if(bar.low >= level || bar.close <= level) continue;
         if(level - bar.low < MinSweepAtrFraction * atr) continue;
        }
      else
        {
         if(bar.high <= level || bar.close >= level) continue;
         if(bar.high - level < MinSweepAtrFraction * atr) continue;
        }
      int oIdx;
      bool haveOpposite = isLong ? RecentPivot(highs, nh, sw, oIdx) : RecentPivot(lows, nl, sw, oIdx);
      if(!haveOpposite) continue;
      double opposite = isLong ? r[oIdx].high : r[oIdx].low;
      int choch = -1;
      int chochEnd = (int)MathMin(lastI, sw + ChochLookback);
      for(int c = sw + 1; c <= chochEnd && choch < 0; c++)
         if(isLong ? r[c].close > opposite : r[c].close < opposite) choch = c;
      if(choch < 0 || lastI - choch > MaxBarsSinceChoch) continue;

      int fvgI; double gb, gt;
      if(!SelectFvg(r, (int)MathMax(sw + 1, choch - 2), lastI, choch, entry, isLong, fvgI, gb, gt)) continue;
      int retest = -1;
      for(int j = fvgI + 1; j <= lastI && retest < 0; j++)
         if(r[j].low <= gt && r[j].high >= gb) retest = j;
      if(retest != lastI) continue; // fire only on the first retest bar

      double stop = isLong ? bar.low - StopAtrBuffer * atr : bar.high + StopAtrBuffer * atr;
      if(isLong ? stop >= entry : stop <= entry) continue;
      double stopAtr = MathAbs(entry - stop) / atr;
      if(stopAtr < MinStopAtr || stopAtr > MaxStopAtr) continue;

      s.direction = isLong ? "long" : "short";
      s.entry = entry;
      s.stop = stop;
      s.atr = atr;
      s.bias = bias;
      s.zoneLow = gb;
      s.zoneHigh = gt;
      s.zoneTime = r[(int)MathMax(fvgI - 2, 0)].time;
      KFillRTargets(s);
      string dir = isLong ? "bullish" : "bearish";
      s.rationale = StringFormat("ICT %s sweep + CHoCH + FVG %.2f-%.2f retest (H4 %s, MT5 EA live)",
                                 dir, gb, gt, KBiasStr(bias));
      s.indicatorsJson = StringFormat(
         "\"structure\":\"%s_choch_fvg\",\"sweep_level\":%.5f,\"choch_level\":%.5f,"
         "\"%s\":%.5f,\"sweep_time\":%s,\"choch_time\":%s,\"fvg_bottom\":%.5f,"
         "\"fvg_top\":%.5f,\"fvg_start_time\":%s,\"retest_time\":%s",
         dir, level, opposite, isLong ? "sweep_low" : "sweep_high",
         isLong ? bar.low : bar.high, KMs(bar.time), KMs(r[choch].time), gb, gt,
         KMs(s.zoneTime), KMs(r[lastI].time));
      return true;
     }
   return false;
  }

bool KDetect(const int shift, KSetup &setup)
  {
   if(shift < 1) return false;
   int lookback = (int)MathMax(StructureLookback, 25);
   MqlRates all[];
   ArraySetAsSeries(all, false);
   int total = CopyRates(_Symbol, SignalPeriod, shift, lookback + 100, all);
   if(total < lookback + 15) return false;
   double atr = KWilderAtr(all, total, 14);
   if(atr <= 0) return false;

   MqlRates r[];
   int n = lookback;
   ArrayResize(r, n);
   for(int k = 0; k < n; k++) r[k] = all[total - n + k];
   int lows[], highs[];
   int nl = KPivotLows(r, n, PivotLeft, PivotRight, lows);
   int nh = KPivotHighs(r, n, PivotLeft, PivotRight, highs);
   if(nl <= 0 || nh <= 0) return false;
   int bias = KHtfBiasAt(shift);

   if(bias >= 0 && Candidate(r, n, lows, nl, highs, nh, atr, bias, true, setup)) return true;
   if(bias <= 0 && Candidate(r, n, lows, nl, highs, nh, atr, bias, false, setup)) return true;
   return false;
  }

int OnInit()  { return KOnInit(); }
void OnDeinit(const int reason) { KOnDeinit(); }
void OnTick() { KOnTick(); }
//+------------------------------------------------------------------+
