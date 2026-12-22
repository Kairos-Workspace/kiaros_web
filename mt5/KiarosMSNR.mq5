//+------------------------------------------------------------------+
//| KiarosMSNR.mq5                                                    |
//| MSNR (Malaysian Support & Resistance) on XAUUSD — live publish,  |
//| no AI gate. Port of signals/strategies/msnr/detector.py.         |
//|                                                                    |
//| Zones come from pivot candle BODIES (open/close), clustered by   |
//| 0.45 ATR. Entries, in priority order:                             |
//|   1. Rejection long/short at a fresh (or once-touched) body zone  |
//|   2. RBS: resistance broken then retested as support (long)       |
//|   3. SBR: support broken then retested as resistance (short)      |
//| H4 EMA9/21: up = longs only, down = shorts only, flat = both.     |
//| Stop beyond the zone + 0.45 ATR (max 3 ATR); TP 1R/2R/3R.        |
//|                                                                    |
//| Needs KiarosCommon.mqh in the same folder. Keep KiarosTickPush    |
//| attached for ticks/candles + outcomes. WebRequest origin:          |
//| https://kairos-fx-ai.vercel.app                                    |
//+------------------------------------------------------------------+
#property copyright "Kiaros"
#property version   "1.01"

#define KIAROS_EA       "KiarosMSNR"
#define KIAROS_LANE     "msnr"
#define KIAROS_STRATEGY "msnr"
#define KIAROS_TAG      "MSNR"
#include "KiarosCommon.mqh"

input int    StructureLookback   = 120;
input int    PivotLeft           = 2;
input int    PivotRight          = 2;
input double ZoneAtrFraction     = 0.45;
input double MinZoneAtr          = 0.08;
input double MinRejectionWickAtr = 0.12;
input double MaxPierceAtr        = 0.55;
input double StopAtrBuffer       = 0.45;
input double MaxStopAtr          = 3.0;
input int    MaxBarsAfterBreak   = 12;
input int    MaxUnfreshTouches   = 1;

struct MZone
  {
   double low;
   double high;
   int    created;
   bool   fresh;
   int    touches;
  };

void BodyBounds(const MqlRates &c, double &lo, double &hi)
  {
   lo = MathMin(c.open, c.close);
   hi = MathMax(c.open, c.close);
   if(hi <= lo)
     {
      double pad = MathAbs(c.close) * 1e-5;
      if(pad == 0) pad = 1e-6;
      lo = c.close - pad;
      hi = c.close + pad;
     }
  }

// Cluster pivot bodies into zones (detector.py _cluster_body_zones).
int ClusterBodyZones(const MqlRates &rates[], const int n, const int &pivots[],
                     const int np, const double atr, MZone &zones[])
  {
   ArrayResize(zones, 0);
   if(np <= 0 || atr <= 0) return 0;
   double mids[], los[], his[];
   int idx[];
   ArrayResize(mids, np); ArrayResize(los, np); ArrayResize(his, np); ArrayResize(idx, np);
   for(int k = 0; k < np; k++)
     {
      BodyBounds(rates[pivots[k]], los[k], his[k]);
      mids[k] = (los[k] + his[k]) / 2.0;
      idx[k] = pivots[k];
     }
   // insertion sort by mid (stable, like Python's sort)
   for(int a = 1; a < np; a++)
     {
      double m = mids[a], l = los[a], h = his[a]; int ix = idx[a];
      int b = a - 1;
      while(b >= 0 && mids[b] > m)
        {
         mids[b + 1] = mids[b]; los[b + 1] = los[b]; his[b + 1] = his[b]; idx[b + 1] = idx[b];
         b--;
        }
      mids[b + 1] = m; los[b + 1] = l; his[b + 1] = h; idx[b + 1] = ix;
     }
   double width = ZoneAtrFraction * atr;
   int count = 0;
   int start = 0;
   for(int k = 1; k <= np; k++)
     {
      if(k < np && mids[k] - mids[k - 1] <= width) continue;
      // finalize group [start, k)
      MZone z;
      z.low = los[start]; z.high = his[start]; z.created = idx[start];
      for(int g = start + 1; g < k; g++)
        {
         z.low = MathMin(z.low, los[g]);
         z.high = MathMax(z.high, his[g]);
         z.created = (int)MathMax(z.created, idx[g]);
        }
      if(z.high - z.low < MinZoneAtr * atr)
        {
         double mid = (z.high + z.low) / 2.0;
         double half = MathMax(MinZoneAtr * atr / 2.0, (z.high - z.low) / 2.0);
         z.low = mid - half;
         z.high = mid + half;
        }
      z.touches = 0;
      for(int j = z.created + 1; j < n - 1; j++) // exclude the signal bar
        {
         double blo, bhi;
         BodyBounds(rates[j], blo, bhi);
         if(bhi >= z.low && blo <= z.high) z.touches++;
        }
      z.fresh = (z.touches == 0);
      ArrayResize(zones, count + 1);
      zones[count++] = z;
      start = k;
     }
   return count;
  }

void FillZoneSetup(KSetup &s, const string direction, const double entry, const double stop,
                   const double atr, const int bias, const MZone &z, const string side,
                   const string mode, const datetime zoneTime, const string extra)
  {
   s.direction = direction;
   s.entry = entry;
   s.stop = stop;
   s.atr = atr;
   s.bias = bias;
   s.zoneLow = z.low;
   s.zoneHigh = z.high;
   s.zoneTime = zoneTime;
   KFillRTargets(s);
   s.rationale = StringFormat("MSNR %s at %s zone %.2f-%.2f (H4 %s, MT5 EA live)",
                              mode, side, z.low, z.high, KBiasStr(bias));
   s.indicatorsJson = StringFormat(
      "\"side\":\"%s\",\"entry_mode\":\"%s\",\"zone_low\":%.5f,\"zone_high\":%.5f,"
      "\"zone_fresh\":%s,\"zone_touches\":%d%s",
      side, mode, z.low, z.high, KBool(z.fresh), z.touches, extra);
  }

bool Usable(const MZone &z) { return z.fresh || z.touches <= MaxUnfreshTouches; }

bool RejectionLong(const MqlRates &r[], const int n, const double atr, const int bias,
                   const MZone &zones[], const int nz, KSetup &s)
  {
   if(bias < 0) return false;
   MqlRates bar = r[n - 1];
   double entry = bar.close;
   if(entry <= bar.open) return false;
   if(MathMin(bar.open, entry) - bar.low < MinRejectionWickAtr * atr) return false;
   int best = -1;
   for(int k = 0; k < nz; k++)
     {
      MZone z = zones[k];
      if(!(z.high < entry && bar.low <= z.high && bar.low >= z.low - MaxPierceAtr * atr && Usable(z))) continue;
      // prefer fresh, then the highest support
      if(best < 0) { best = k; continue; }
      MZone b = zones[best];
      if((z.fresh && !b.fresh) || (z.fresh == b.fresh && z.high > b.high)) best = k;
     }
   if(best < 0) return false;
   MZone z = zones[best];
   double stop = z.low - StopAtrBuffer * atr;
   if(stop >= entry || !KRiskOk(entry, stop, atr, MaxStopAtr)) return false;
   FillZoneSetup(s, "long", entry, stop, atr, bias, z, "support", "rejection",
                 r[z.created].time, ",\"reject_time\":" + KMs(bar.time));
   return true;
  }

bool RejectionShort(const MqlRates &r[], const int n, const double atr, const int bias,
                    const MZone &zones[], const int nz, KSetup &s)
  {
   if(bias > 0) return false;
   MqlRates bar = r[n - 1];
   double entry = bar.close;
   if(entry >= bar.open) return false;
   if(bar.high - MathMax(bar.open, entry) < MinRejectionWickAtr * atr) return false;
   int best = -1;
   for(int k = 0; k < nz; k++)
     {
      MZone z = zones[k];
      if(!(z.low > entry && bar.high >= z.low && bar.high <= z.high + MaxPierceAtr * atr && Usable(z))) continue;
      // prefer fresh, then the lowest resistance
      if(best < 0) { best = k; continue; }
      MZone b = zones[best];
      if((z.fresh && !b.fresh) || (z.fresh == b.fresh && z.low < b.low)) best = k;
     }
   if(best < 0) return false;
   MZone z = zones[best];
   double stop = z.high + StopAtrBuffer * atr;
   if(stop <= entry || !KRiskOk(entry, stop, atr, MaxStopAtr)) return false;
   FillZoneSetup(s, "short", entry, stop, atr, bias, z, "resistance", "rejection",
                 r[z.created].time, ",\"reject_time\":" + KMs(bar.time));
   return true;
  }

// Newest bar in the break window (excluding the signal bar) closing beyond the zone.
int FindBreak(const MqlRates &r[], const int n, const MZone &z, const bool up)
  {
   int last = n - 1;
   int lo = (int)MathMax(z.created + 1, last - MaxBarsAfterBreak);
   for(int i = last - 1; i >= lo; i--)
     {
      if(up && r[i].close > z.high) return i;
      if(!up && r[i].close < z.low) return i;
     }
   return -1;
  }

void SortZoneOrder(const MZone &zones[], const int nz, const bool byHighDesc, int &order[])
  {
   ArrayResize(order, nz);
   for(int k = 0; k < nz; k++) order[k] = k;
   for(int a = 1; a < nz; a++)
     {
      int v = order[a];
      int b = a - 1;
      while(b >= 0 && (byHighDesc ? zones[order[b]].high < zones[v].high
                                  : zones[order[b]].low > zones[v].low))
        {
         order[b + 1] = order[b];
         b--;
        }
      order[b + 1] = v;
     }
  }

bool RbsLong(const MqlRates &r[], const int n, const double atr, const int bias,
             const MZone &res[], const int nz, KSetup &s)
  {
   if(bias < 0) return false;
   MqlRates bar = r[n - 1];
   double entry = bar.close;
   if(entry <= bar.open) return false;
   if(MathMin(bar.open, entry) - bar.low < MinRejectionWickAtr * atr) return false;
   int order[];
   SortZoneOrder(res, nz, true, order);
   for(int o = 0; o < nz; o++)
     {
      MZone z = res[order[o]];
      int br = FindBreak(r, n, z, true);
      if(br < 0) continue;
      bool failed = false;
      for(int j = br + 1; j < n - 1 && !failed; j++) if(r[j].close < z.low) failed = true;
      if(failed) continue;
      if(!(bar.low <= z.high && bar.low >= z.low - MaxPierceAtr * atr)) continue;
      if(entry <= z.low) continue;
      z.fresh = false;
      double stop = z.low - StopAtrBuffer * atr;
      if(stop >= entry || !KRiskOk(entry, stop, atr, MaxStopAtr)) continue;
      FillZoneSetup(s, "long", entry, stop, atr, bias, z, "rbs", "rbs", r[br].time,
                    ",\"break_time\":" + KMs(r[br].time) + ",\"retest_time\":" + KMs(bar.time));
      return true;
     }
   return false;
  }

bool SbrShort(const MqlRates &r[], const int n, const double atr, const int bias,
              const MZone &sup[], const int nz, KSetup &s)
  {
   if(bias > 0) return false;
   MqlRates bar = r[n - 1];
   double entry = bar.close;
   if(entry >= bar.open) return false;
   if(bar.high - MathMax(bar.open, entry) < MinRejectionWickAtr * atr) return false;
   int order[];
   SortZoneOrder(sup, nz, false, order);
   for(int o = 0; o < nz; o++)
     {
      MZone z = sup[order[o]];
      int br = FindBreak(r, n, z, false);
      if(br < 0) continue;
      bool failed = false;
      for(int j = br + 1; j < n - 1 && !failed; j++) if(r[j].close > z.high) failed = true;
      if(failed) continue;
      if(!(bar.high >= z.low && bar.high <= z.high + MaxPierceAtr * atr)) continue;
      if(entry >= z.high) continue;
      z.fresh = false;
      double stop = z.high + StopAtrBuffer * atr;
      if(stop <= entry || !KRiskOk(entry, stop, atr, MaxStopAtr)) continue;
      FillZoneSetup(s, "short", entry, stop, atr, bias, z, "sbr", "sbr", r[br].time,
                    ",\"break_time\":" + KMs(r[br].time) + ",\"retest_time\":" + KMs(bar.time));
      return true;
     }
   return false;
  }

bool KDetect(const int shift, KSetup &setup)
  {
   if(shift < 1) return false;
   int lookback = (int)MathMax(StructureLookback, 40);
   // Extra history so the Wilder ATR has converged like the engine's.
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
   MZone sup[], res[];
   int ns = ClusterBodyZones(r, n, lows, nl, atr, sup);
   int nr = ClusterBodyZones(r, n, highs, nh, atr, res);
   int bias = KHtfBiasAt(shift);

   if(RejectionLong(r, n, atr, bias, sup, ns, setup)) return true;
   if(RejectionShort(r, n, atr, bias, res, nr, setup)) return true;
   if(RbsLong(r, n, atr, bias, res, nr, setup)) return true;
   return SbrShort(r, n, atr, bias, sup, ns, setup);
  }

int OnInit()  { return KOnInit(); }
void OnDeinit(const int reason) { KOnDeinit(); }
void OnTick() { KOnTick(); }
//+------------------------------------------------------------------+
