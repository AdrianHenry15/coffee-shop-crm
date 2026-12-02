begin;

alter table public.wm_stripe_subscription_events
  add column stripe_livemode boolean;

comment on column
  public.wm_stripe_subscription_events.stripe_livemode
is 'Stripe event mode. NULL means the mode of a legacy record is unknown.';

notify pgrst, 'reload schema';

commit;