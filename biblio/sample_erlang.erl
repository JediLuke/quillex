%%%-------------------------------------------------------------------
%%% @doc Sample Erlang for exercising Quillex highlighting and folding.
%%%
%%% Uses Makeup's dedicated ErlangLexer (not syntect), so this is a good
%%% file to compare against sample_lisp.lisp and friends — the two lexer
%%% families classify tokens slightly differently.
%%% @end
%%%-------------------------------------------------------------------
-module(sample_erlang).

-behaviour(gen_server).

-export([start_link/0, stop/0, push/1, drain/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-define(SERVER, ?MODULE).
-define(MAX_QUEUE, 1024).
-define(FLUSH_INTERVAL, 5000).

-record(state, {
    queue = [] :: [term()],
    dropped = 0 :: non_neg_integer(),
    timer :: reference() | undefined
}).

-type outcome() :: {ok, term()} | {error, atom()}.

%%====================================================================
%% API
%%====================================================================

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

stop() ->
    gen_server:stop(?SERVER).

-spec push(term()) -> ok.
push(Item) ->
    gen_server:cast(?SERVER, {push, Item}).

-spec drain() -> [term()].
drain() ->
    gen_server:call(?SERVER, drain, 10000).

%%====================================================================
%% gen_server callbacks
%%====================================================================

init([]) ->
    process_flag(trap_exit, true),
    Timer = erlang:send_after(?FLUSH_INTERVAL, self(), flush),
    {ok, #state{timer = Timer}}.

handle_call(drain, _From, State = #state{queue = Queue}) ->
    {reply, lists:reverse(Queue), State#state{queue = []}};
handle_call(Request, _From, State) ->
    {reply, {error, {unknown_request, Request}}, State}.

handle_cast({push, Item}, State = #state{queue = Queue, dropped = Dropped}) ->
    case length(Queue) of
        Len when Len >= ?MAX_QUEUE ->
            {noreply, State#state{dropped = Dropped + 1}};
        _ ->
            {noreply, State#state{queue = [Item | Queue]}}
    end;
handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(flush, State = #state{queue = Queue, timer = OldTimer}) ->
    _ = erlang:cancel_timer(OldTimer),
    ok = flush_queue(lists:reverse(Queue)),
    Timer = erlang:send_after(?FLUSH_INTERVAL, self(), flush),
    {noreply, State#state{queue = [], timer = Timer}};
handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, #state{queue = Queue}) ->
    _ = flush_queue(lists:reverse(Queue)),
    ok.

%%====================================================================
%% Internal
%%====================================================================

-spec flush_queue([term()]) -> ok.
flush_queue([]) ->
    ok;
flush_queue(Items) ->
    lists:foreach(
        fun(Item) ->
            case classify(Item) of
                {ok, Value} ->
                    io:format("ok: ~p~n", [Value]);
                {error, Reason} ->
                    io:format("dropped ~p because ~p~n", [Item, Reason])
            end
        end,
        Items
    ),
    ok.

-spec classify(term()) -> outcome().
classify(Item) when is_integer(Item), Item > 0 ->
    {ok, Item * 2};
classify(Item) when is_binary(Item) ->
    case byte_size(Item) of
        0 -> {error, empty};
        N when N > 255 -> {error, too_long};
        _ -> {ok, Item}
    end;
classify({tuple, A, B}) ->
    {ok, {A, B}};
classify(_Other) ->
    {error, unsupported}.

%% A fold or two, and a list comprehension, purely for the token variety.
squares(N) when is_integer(N), N >= 0 ->
    [X * X || X <- lists:seq(1, N), X rem 2 =:= 1].

total(N) ->
    lists:foldl(fun(X, Acc) -> Acc + X end, 0, squares(N)).
