//+------------------------------------------------------------------+
//| KiarosSRLimit.mq5                                                 |
//| S/R limit on XAUUSD — live publish, no AI gate.                  |
//| Port of signals/strategies/sr_limit/detector.py (+ sr_zone        |
//| zone clustering).                                                 |
//|                                                                    |
//| Zones: swing-pivot lows (support) / highs (resistance) of the     |
//| bars BEFORE the signal bar, clustered at 0.5 ATR, >= 2 touches.   |
//| Long: the closed H1 bar opened above a support zone's top edge and |
//| traded down into it — a resting buy limit there would have filled. |
//| Entry = zone top (or the open on a gap), stop = zone low - 0.5 ATR.|
//| Short mirrors it at resistance. H4 EMA9/21 opposite = skip.       |
//| The signal posts at the bar close, after the fill (backtest model).|
//|                                                                    |
//| Needs KiarosCommon.mqh in the same folder.                         |
//+------------------------------------------------------------------+
#property copyright "Kiaros"
#property version   "1.01"

#define KIAROS_EA       "KiarosSRLimit"
#define KIAROS_LANE     "sr_limit"
#define KIAROS_STRATEGY "sr_limit"
#define KIAROS_TAG      "S/R"
#include "KiarosCommon.mqh"

input int    StructureLookback = 120;
input int    PivotLeft         = 2;
input int    PivotRight        = 2;
input double ZoneAtrFraction   = 0.5;
input int    MinTouches        = 2;
input double StopAtrBuffer     = 0.5;
input double MaxStopAtr        = 2.5;

struct SZone
  {
   double low;
   double high;
   int    touches;
  };

// sr_zone._cluster_zones: sort pivot prices, single-linkage at ZoneAtrFraction*ATR.
int ClusterZones(const MqlRates &r[], const int &pivots[], const int np, const bool lows,
                 const double atr, SZone &zones[])
  {
   ArrayResize(zones, 0);
   if(np <= 0 || atr <= 0) return 0;
   double prices[];
   ArrayResize(prices, np);
   for(int k = 0; k < np; k++) prices[k] = lows ? r[pivots[k]].low : r[pivots[k]].high;
   ArraySort(prices);
   double width = ZoneAtrFraction * atr;
   int count = 0;
   int start = 0;
   for(int k = 1; k <= np; k++)
     {
      if(k < np && prices[k] - prices[k - 1] <= width) continue;
      int touches = k - start;
      if(touches >= MinTouches)
        {
         ArrayResize(zones, count + 1);
         zones[count].low = prices[start];
         zones[count].high = prices[k - 1];
         zones[count].touches = touches;
         count++;
        }
      start = k;
     }
   return count;
  }

void FillSr(KSetup &s, const string direction, const double entry, const double stop,
            const double atr, const int bias, const SZone &z, const string side, const datetime t)
  {
   s.direction = direction;
   s.entry = entry;
   s.stop = stop;
   s.atr = atr;
   s.bias = bias;
   s.zoneLow = z.low;
   s.zoneHigh = z.high;
   s.zoneTime = t;
   KFillRTargets(s);
   s.rationale = StringFormat("S/R limit at %s zone %.2f-%.2f, %d touches (H4 %s, MT5 EA live)",
                              side, z.low, z.high, z.touches, KBiasStr(bias));
   s.indicatorsJson = StringFormat(
      "\"side\":\"%s\",\"zone_low\":%.5f,\"zone_high\":%.5f,\"touches\":%d,\"entry_style\":\"limit\"",
      side, z.low, z.high, z.touches);
  }

bool KDetect(const int shift, KSetup &setup)
  {
   if(shift < 1) return false;
   int lookback = (int)MathMax(StructureLookback, 40);
   MqlRates all[];
   ArraySetAsSeries(all, false);
   int total = CopyRates(_Symbol, SignalPeriod, shift, lookback + 100, all);
   if(total < lookback + 15) return false;
   double atr = KWilderAtr(all, total, 14);
   if(atr <= 0) return false;

   // prior = the window without the signal bar (zones never see the fill bar)
   int n = lookback - 1;
   MqlRates prior[];
   ArrayResize(prior, n);
   for(int k = 0; k < n; k++) prior[k] = all[total - lookback + k];
   MqlRates bar = all[total - 1];

   int lowIdx[], highIdx[];
   int nl = KPivotLows(prior, n, PivotLeft, PivotRight, lowIdx);
   int nh = KPivotHighs(prior, n, PivotLeft, PivotRight, highIdx);
   SZone sup[], res[];
   int ns = ClusterZones(prior, lowIdx, nl, true, atr, sup);
   int nr = ClusterZones(prior, highIdx, nh, false, atr, res);
   int bias = KHtfBiasAt(shift);

   // Long: resting bid at a support top the bar traded down into from above.
   int best = -1;
   for(int k = 0; k < ns; k++)
      if(bar.low <= sup[k].high && sup[k].high < bar.open)
         if(best < 0 || sup[k].high > sup[best].high) best = k;
   if(best >= 0 && bias >= 0)
     {
      double entry = MathMin(sup[best].high, bar.open);
      double stop = sup[best].low - StopAtrBuffer * atr;
      if(stop < entry && KRiskOk(entry, stop, atr, MaxStopAtr))
        {
         FillSr(setup, "long", entry, stop, atr, bias, sup[best], "support", bar.time);
         return true;
        }
     }

   // Short: resting offer at a resistance bottom the bar traded up into from below.
   best = -1;
   for(int k = 0; k < nr; k++)
      if(bar.high >= res[k].low && res[k].low > bar.open)
         if(best < 0 || res[k].low < res[best].low) best = k;
   if(best >= 0 && bias <= 0)
     {
      double entry = MathMax(res[best].low, bar.open);
      double stop = res[best].high + StopAtrBuffer * atr;
      if(stop > entry && KRiskOk(entry, stop, atr, MaxStopAtr))
        {
         FillSr(setup, "short", entry, stop, atr, bias, res[best], "resistance", bar.time);
         return true;
        }
     }
   return false;
  }

int OnInit()  { return KOnInit(); }
void OnDeinit(const int reason) { KOnDeinit(); }
void OnTick() { KOnTick(); }
//+------------------------------------------------------------------+
