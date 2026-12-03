-- 038: Stop people writing rows in someone else's name (QA_REPORT BUG-002)
--
-- notifications, beta_feedback, click_events and outfit_views all had
-- INSERT ... WITH CHECK (true), so anyone, even logged out, could create a
-- notification that appears to come from any user.
--
-- After this:
--   notifications                 signed-in only, and only as yourself
--   feedback, clicks, views       logged out still works, but never as another user
--
-- Existing rows are untouched. Safe to run more than once. All or nothing.

BEGIN;

-- Permissive policies are OR-ed together, so one leftover open policy would undo
-- this. Drop every INSERT policy on these tables, whatever it is called.
DO $$
DECLARE
  p record;
BEGIN
  FOR p IN
    SELECT tablename, policyname, cmd
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('notifications', 'beta_feedback', 'click_events', 'outfit_views')
      AND cmd IN ('INSERT', 'ALL')
  LOOP
    IF p.cmd = 'ALL' THEN
      RAISE EXCEPTION 'Policy "%" on % covers ALL commands and may still allow inserts. Review it by hand; nothing was changed.',
        p.policyname, p.tablename;
    END IF;
    EXECUTE format('DROP POLICY %I ON public.%I', p.policyname, p.tablename);
  END LOOP;
END $$;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.beta_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.click_events  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.outfit_views  ENABLE ROW LEVEL SECURITY;

CREATE POLICY "notifications_insert_as_self" ON public.notifications
  FOR INSERT TO authenticated
  WITH CHECK (actor_id = (SELECT auth.uid()));

CREATE POLICY "feedback_insert_own_or_anonymous" ON public.beta_feedback
  FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR user_id = (SELECT auth.uid()));

CREATE POLICY "clicks_insert_own_or_anonymous" ON public.click_events
  FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR user_id = (SELECT auth.uid()));

CREATE POLICY "views_insert_own_or_anonymous" ON public.outfit_views
  FOR INSERT TO anon, authenticated
  WITH CHECK (user_id IS NULL OR user_id = (SELECT auth.uid()));

COMMIT;
