defmodule MeuBot.Application do
  @moduledoc "Inicia e supervisiona os processos do GHOST."

  use Application

  @impl true
  def start(_type, _args) do
    children =
      if Application.fetch_env!(:meu_bot, :start_discord) do
        [MeuBot.Store, MeuBot.Consumer]
      else
        []
      end

    Supervisor.start_link(children, strategy: :one_for_one, name: MeuBot.Supervisor)
  end

  @doc false
  def filter_log(event, token) do
    # Relatórios de supervisão podem incluir argumentos de inicialização de dependências.
    if :binary.match(:erlang.term_to_binary(event), token) == :nomatch,
      do: :ignore,
      else: :stop
  end
end
