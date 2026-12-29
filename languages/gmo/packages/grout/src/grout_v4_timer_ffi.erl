%% Erlang FFI for the V4 reanalysis probe's timer — the cross-check counterpart
%% of test/grout/v4_timer.mjs (editors/perf's perf_ffi.mjs is the pattern).
%% grout ships javascript-only per O-G4-A; this exists so the beam CROSS-CHECK
%% (evidence, not a supported target) stays compilable with the probe in the
%% suite. Measurement infrastructure, never editor logic.
-module(grout_v4_timer_ffi).
-export([now_ms/0]).

now_ms() ->
    erlang:monotonic_time(millisecond) * 1.0.