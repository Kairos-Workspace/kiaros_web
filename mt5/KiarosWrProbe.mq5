//+------------------------------------------------------------------+
//| KiarosWrProbe.mq5 — one-shot WebRequest health check              |
//+------------------------------------------------------------------+
#property copyright "Kiaros"
#property version   "1.00"
#property strict

input string ApiUrl = "https://kairos-fx-ai.vercel.app/api/mt5/tick";
input string WebhookSecret = "";

int OnInit()
  {
   if(StringLen(WebhookSecret) < 8)
     {
      Print("WrProbe: set WebhookSecret");
      return INIT_PARAMETERS_INCORRECT;
     }
   char post[];
   char result[];
   string resultHeaders;
   string body = "{\"symbol\":\"XAUUSD\",\"bid\":3600.1,\"ask\":3600.3,\"time\":1732680000}";
   StringToCharArray(body, post, 0, WHOLE_ARRAY, CP_UTF8);
   ArrayResize(post, ArraySize(post) - 1);
   string headers = "Content-Type: application/json\r\nAuthorization: Bearer " + WebhookSecret + "\r\n";
   ResetLastError();
   ulong t0 = GetTickCount64();
   int status = WebRequest("POST", ApiUrl, headers, 15000, post, result, resultHeaders);
   ulong dt = GetTickCount64() - t0;
   int err = GetLastError();
   string resp = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   Print("WrProbe: status=", status, " err=", err, " ms=", dt,
         " resp=", StringSubstr(resp, 0, 180),
         " hdr=", StringSubstr(resultHeaders, 0, 120));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) {}
void OnTick() {}
