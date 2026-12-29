-module(seq_compiler_ffi).
-export([argv/0, read_file/1, write_file/2, read_stdin/0, halt/1,
         read_line/0, read_exact/1, write_stdout/1]).

-spec argv() -> list(string()).
argv() ->
    % init:get_plain_arguments/0 is available on the runtimes this
    % project supports (init:get_arguments/1 and os:getargv/0 are not).
    % It returns charlists; Gleam strings are binaries.
    [list_to_binary(A) || A <- init:get_plain_arguments()].

-spec read_file(string()) -> {ok, string()} | {error, string()}.
read_file(Path) ->
    case file:read_file(Path) of
        {ok, Bin} -> {ok, Bin};
        {error, Reason} -> {error, atom_to_list(Reason)}
    end.

-spec write_file(string(), string()) -> ok | {error, string()}.
write_file(Path, Contents) ->
    case file:write_file(Path, Contents) of
        ok -> {ok, ok};
        {error, Reason} -> {error, atom_to_list(Reason)}
    end.

-spec read_stdin() -> string().
read_stdin() ->
    % file:read_file(standard_io) is enoent on this OTP runtime;
    % read line by line instead.
    iolist_to_binary(read_stdin_lines()).

read_stdin_lines() ->
    case io:get_line("") of
        eof -> [];
        {error, _Reason} -> [];
        Line -> [Line | read_stdin_lines()]
    end.

-spec halt(integer()) -> no_return().
halt(Code) ->
    erlang:halt(Code).

%% LSP stdio shell (seq_compiler/lsp_main): byte-exact reads and writes
%% over standard_io, which io:get_line / io:format handle as raw bytes.
% The Gleam declarations promise Result(String, Nil), i.e. {ok, _} |
% {error, nil} - a bare eof atom does not match that shape and crashes
% the caller's case. Map every EOF / read failure onto {error, nil}.
-spec read_line() -> {ok, string()} | {error, nil}.
read_line() ->
    case io:get_line("") of
        eof -> {error, nil};
        {error, _Reason} -> {error, nil};
        Line -> {ok, Line}
    end.

-spec read_exact(integer()) -> {ok, string()} | {error, nil}.
read_exact(N) ->
    case file:read(standard_io, N) of
        {ok, Bin} -> {ok, Bin};
        {error, _Reason} -> {error, nil}
    end.

-spec write_stdout(string()) -> ok.
write_stdout(Bin) ->
    ok = io:format("~s", [Bin]),
    ok.
