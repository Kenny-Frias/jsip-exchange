(** Glue that boots a scenario into a running exchange + ecosystem of bots. *)

open! Core
open! Async

(** Bring up the oracle/news/bots described by [config] on [port].

    Normally this also boots a fresh exchange on [port]; when [attach] is
    [true] it instead connects the bots to an exchange {e already} listening
    on [port], so several scenarios can pile their bots onto one shared
    exchange (only one process may own the port, so only the first should run
    without [attach]). Attaching bots must trade symbols the running exchange
    knows, or their orders come back as [Order_reject "unknown symbol"].

    Resolves only when the exchange closes (never, when attached). Each bot's
    tick loop is leaked via [don't_wait_for]. *)
val run
  :  Scenario_config.t
  -> port:int
  -> seed:int
  -> attach:bool
  -> unit Deferred.t
