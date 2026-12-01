-- DB-backed sliding/fixed-window burst rate limiting for AI Edge Functions (Audit #3)

CREATE TABLE IF NOT EXISTS public.api_rate_limits (
  user_id uuid NOT NULL,
  endpoint text NOT NULL,
  window_start timestamptz NOT NULL,
  request_count integer NOT NULL DEFAULT 1,
  PRIMARY KEY (user_id, endpoint, window_start)
);

ALTER TABLE public.api_rate_limits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.api_rate_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.check_and_increment_rate_limit(
  p_user_id uuid,
  p_endpoint text,
  p_max_requests integer,
  p_window_seconds integer
)
RETURNS TABLE(allowed boolean, retry_after_seconds integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_now timestamptz := now();
  v_epoch bigint;
  v_window_epoch bigint;
  v_window_start timestamptz;
  v_count integer;
  v_retry integer;
BEGIN
  IF p_user_id IS NULL OR p_endpoint IS NULL OR p_max_requests <= 0 OR p_window_seconds <= 0 THEN
    RETURN QUERY SELECT false, 60;
    RETURN;
  END IF;

  v_epoch := floor(extract(epoch FROM v_now))::bigint;
  v_window_epoch := (v_epoch / p_window_seconds) * p_window_seconds;
  v_window_start := to_timestamp(v_window_epoch);
  v_retry := GREATEST(1, (v_window_epoch + p_window_seconds - v_epoch)::integer);

  -- Prune stale windows older than 1 hour for this user & endpoint
  DELETE FROM public.api_rate_limits
  WHERE user_id = p_user_id
    AND endpoint = p_endpoint
    AND window_start < (v_now - interval '1 hour');

  INSERT INTO public.api_rate_limits (user_id, endpoint, window_start, request_count)
  VALUES (p_user_id, p_endpoint, v_window_start, 1)
  ON CONFLICT (user_id, endpoint, window_start)
  DO UPDATE SET request_count = public.api_rate_limits.request_count + 1
  RETURNING request_count INTO v_count;

  IF v_count <= p_max_requests THEN
    RETURN QUERY SELECT true, 0;
  ELSE
    RETURN QUERY SELECT false, v_retry;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_increment_rate_limit(uuid, text, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_and_increment_rate_limit(uuid, text, integer, integer) TO service_role;
