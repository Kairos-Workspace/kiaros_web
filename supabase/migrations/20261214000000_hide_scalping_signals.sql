-- Keep paused scalping lanes out of signal statistics while retaining their
-- historical rows for outcome tracking.
drop function if exists public.get_signal_stats(text);
create or replace function public.get_signal_stats(p_timeframe text default null)
returns table (
    total int,
    avg_confidence int,
    longs int,
    shorts int,
    tp_hits int,
    partial_wins int,
    sl_hits int
)
language sql
stable
security invoker
as $$
    select
        count(*)::int as total,
        coalesce(round(avg(confidence)), 0)::int as avg_confidence,
        count(*) filter (where direction = 'long')::int as longs,
        count(*) filter (where direction = 'short')::int as shorts,
        count(*) filter (where status in ('tp_hit', 'tp3_hit'))::int as tp_hits,
        count(*) filter (
            where (status in ('tp1_hit', 'tp2_hit') and closed_at is not null)
               or (status = 'sl_hit' and tp1_hit_at is not null)
        )::int as partial_wins,
        count(*) filter (
            where status = 'sl_hit' and tp1_hit_at is null
        )::int as sl_hits
    from public.signals
    where shadow = false
      and (timeframe is null or timeframe not in ('1m', '5m', '15m'))
      and (p_timeframe is null or timeframe = p_timeframe);
$$;

grant execute on function public.get_signal_stats(text) to anon, authenticated;
