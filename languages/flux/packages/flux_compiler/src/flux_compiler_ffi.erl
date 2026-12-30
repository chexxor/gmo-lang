-module(flux_compiler_ffi).
-export([argv/0, read_file/1, write_file/2, halt/1]).

-spec argv() -> list(string()).
argv() ->
    [list_to_binary(A) || A <- init:get_plain_arguments()].

-spec read_file(string()) -> {ok, string()} | {error, string()}.
read_file(Path) ->
    case file:read_file(Path) of
        {ok, Bin} -> {ok, Bin};
        {error, Reason} -> {error, atom_to_list(Reason)}
    end.

-spec write_file(string(), string()) -> {ok, nil} | {error, string()}.
write_file(Path, Contents) ->
    case file:write_file(Path, Contents) of
        ok -> {ok, nil};
        {error, Reason} -> {error, atom_to_list(Reason)}
    end.

-spec halt(integer()) -> no_return().
halt(Code) ->
    erlang:halt(Code).
