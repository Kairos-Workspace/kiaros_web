//+------------------------------------------------------------------+
//| KiarosTelegram.mqh                                                |
//| VPS Telegram text alerts. Token/channel/topic stay in EA inputs.  |
//| Allow WebRequest for https://api.telegram.org                     |
//+------------------------------------------------------------------+
#property strict

input string TelegramBotToken   = ""; // Bot token from Vercel TELEGRAM_BOT_TOKEN
input string TelegramChannelId  = ""; // TELEGRAM_CHANNEL_ID
input int    TelegramTopicId    = 3;  // Signals forum topic

bool KTelegramReady()
  {
   return StringLen(TelegramBotToken) >= 8 && StringLen(TelegramChannelId) >= 2;
  }

string KUrlEncode(const string raw)
  {
   uchar bytes[];
   int n = StringToCharArray(raw, bytes, 0, WHOLE_ARRAY, CP_UTF8);
   string out = "";
   for(int i = 0; i < n; i++)
     {
      uchar ch = bytes[i];
      if(ch == 0) break;
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
         (ch >= '0' && ch <= '9') || ch == '-' || ch == '_' || ch == '.' || ch == '~')
         out += CharToString(ch);
      else if(ch == ' ')
         out += "%20";
      else
         out += StringFormat("%%%02X", ch);
     }
   return out;
  }

string KPublicTimeframe(const string timeframe)
  {
   string tf = timeframe;
   StringToLower(tf);
   if(tf == "bbma" || tf == "smc" || tf == "msnr" || tf == "sr_limit" ||
      tf == "ict_fvg" || tf == "1h")
      return "H1";
   if(tf == "bbma_m15" || tf == "15m") return "M15";
   if(tf == "bbma_h4" || tf == "4h") return "H4";
   if(tf == "5m") return "M5";
   if(tf == "1m") return "M1";
   if(StringLen(timeframe) < 1) return "—";
   return timeframe;
  }

string KHtmlEscape(const string raw)
  {
   string out = raw;
   StringReplace(out, "&", "&amp;");
   StringReplace(out, "<", "&lt;");
   StringReplace(out, ">", "&gt;");
   return out;
  }

bool KQueueTelegramText(const string text)
  {
   string name = "kiaros-tg-" + IntegerToString(GetTickCount()) + "-" +
                 IntegerToString(MathRand()) + ".txt";
   int h = FileOpen(name, FILE_WRITE|FILE_BIN|FILE_COMMON);
   if(h == INVALID_HANDLE)
     {
      Print("KiarosTelegram: queue open failed ", GetLastError());
      return false;
     }
   uchar bytes[];
   int n = StringToCharArray(text, bytes, 0, WHOLE_ARRAY, CP_UTF8);
   if(n > 0 && bytes[n - 1] == 0) n--;
   if(n > 0) FileWriteArray(h, bytes, 0, n);
   FileClose(h);
   Print("KiarosTelegram: queued ", name);
   return true;
  }

bool KSendTelegramText(const string text)
  {
   if(!KTelegramReady()) return false;
   string url = "https://api.telegram.org/bot" + TelegramBotToken + "/sendMessage";
   string body = "chat_id=" + KUrlEncode(TelegramChannelId) +
                 "&message_thread_id=" + IntegerToString(TelegramTopicId) +
                 "&parse_mode=HTML&text=" + KUrlEncode(text);
   char post[];
   char result[];
   string resultHeaders;
   StringToCharArray(body, post, 0, StringLen(body));
   int n = ArraySize(post);
   if(n > 0 && post[n - 1] == 0) ArrayResize(post, n - 1);
   string headers = "Content-Type: application/x-www-form-urlencoded\r\n";
   int status = WebRequest("POST", url, headers, 8000, post, result, resultHeaders);
   if(status != 200)
     {
      status = WebRequest("POST", url, headers, 8000, post, result, resultHeaders);
     }
   if(status != 200)
     {
      Print("KiarosTelegram: send failed HTTP ", status, " err ", GetLastError());
      return KQueueTelegramText(text);
     }
   return true;
  }

string KFormatSetupAlert(const string symbol, const string timeframe,
                         const string direction, const double entry,
                         const double stop, const double tp1,
                         const double tp2, const double tp3)
  {
   string dot = direction == "long" ? "🟢" : "🔴";
   double risk = MathAbs(entry - stop);
   double reward = MathAbs(tp3 - entry);
   string rr = risk > 0.0 ? DoubleToString(reward / risk, 2) : "—";
   string dir = direction;
   StringToUpper(dir);
   return StringFormat(
      "%s %s · %s · %s\nEntry  <code>%.5f</code> · SL  <code>%.5f</code>\n"
      "TP1 <code>%.5f</code> · TP2 <code>%.5f</code> · TP3 <code>%.5f</code>\n"
      "R:R 1 : %s · after TP1 move SL → entry\n"
      "<i>Algorithmic Intelligence confirmed setup</i>",
      dot, dir, KHtmlEscape(symbol), KPublicTimeframe(timeframe),
      entry, stop, tp1, tp2, tp3, rr);
  }

string KFormatOutcomeAlert(const string symbol, const string timeframe,
                           const string direction, const double entry,
                           const double stop, const double tp1,
                           const double tp2, const double tp3,
                           const string outcome)
  {
   string emoji = "•";
   string title = outcome;
   double exitPrice = tp1;
   if(outcome == "sl_hit") { emoji = "🛑"; title = "STOP LOSS"; exitPrice = stop; }
   else if(outcome == "be_hit") { emoji = "⚪"; title = "BREAKEVEN"; exitPrice = entry; }
   else if(outcome == "tp1_hit") { emoji = "✅"; title = "TP1 HIT"; exitPrice = tp1; }
   else if(outcome == "tp2_hit") { emoji = "✅"; title = "TP2 HIT"; exitPrice = tp2; }
   else if(outcome == "tp3_hit") { emoji = "🏆"; title = "TP3 HIT"; exitPrice = tp3; }
   else if(outcome == "tp_hit") { emoji = "🏆"; title = "TAKE PROFIT"; exitPrice = tp3 > 0 ? tp3 : tp1; }

   double move = exitPrice - entry;
   if(direction == "short") move = -move;
   if(MathAbs(move) < 0.0000001) move = 0.0;
   string dir = direction;
   StringToUpper(dir);
   string text = StringFormat(
      "%s <b>%s</b> · <b>%s</b> · <code>%s</code> · <b>%s</b>\n"
      "Entry <code>%.5f</code> → <code>%.5f</code>  (%+.2f)",
      emoji, title, KHtmlEscape(symbol), KPublicTimeframe(timeframe), dir,
      entry, exitPrice, move);
   if(outcome == "tp1_hit") text += "\n<i>Next: TP2</i>";
   else if(outcome == "tp2_hit") text += "\n<i>Next: TP3</i>";
   return text;
  }
