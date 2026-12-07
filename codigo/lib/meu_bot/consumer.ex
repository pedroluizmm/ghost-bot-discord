defmodule MeuBot.Consumer do
  @moduledoc "Recebe eventos Discord, despacha comandos e envia a resposta."

  use Nostrum.Consumer
  require Logger

  alias MeuBot.{Commands, Embeds, Http}
  alias Nostrum.Api
  alias Nostrum.Struct.{Message, User}

  @impl true
  def handle_event({:MESSAGE_CREATE, %Message{author: %User{bot: true}}, _state}), do: :ok

  def handle_event(
        {:MESSAGE_CREATE,
         %Message{author: %User{id: id}, channel_id: channel, guild_id: guild, content: content},
         _state}
      )
      when is_integer(id) and is_binary(content) do
    parts = split_head(content)

    case dispatch(parts, id, guild, Http) do
      :ignore ->
        :ok

      result ->
        embed = Embeds.render(result, List.first(parts))

        case Api.Message.create(channel, embeds: [embed], allowed_mentions: :none) do
          {:ok, _message} -> :ok
          {:error, _reason} -> Logger.warning("GHOST: falha ao enviar uma resposta ao Discord.")
        end
    end
  rescue
    _ -> Logger.error("GHOST: falha inesperada no processamento de uma mensagem do Discord.")
  catch
    :exit, _ -> Logger.error("GHOST: processamento de uma mensagem do Discord interrompido.")
  end

  @doc false
  def route(content, user_id, guild_id, http \\ Http) do
    content
    |> split_head()
    |> dispatch(user_id, guild_id, http)
  end

  defp dispatch(["!briefing"], _user, _guild, http), do: Commands.briefing(http)
  defp dispatch(["!hash", digest], _user, _guild, http), do: Commands.hash(digest, http)
  defp dispatch(["!audit", package], _user, _guild, http), do: Commands.audit(package, http)

  defp dispatch(["!dns", rest], _user, _guild, http) do
    case String.split(rest) do
      [domain, type] -> Commands.dns(domain, type, http)
      _ -> usage("!dns DOMINIO TIPO")
    end
  end

  defp dispatch(["!case", rest], user, nil, _http) do
    rest |> split_head() |> Commands.casebook(user)
  end

  defp dispatch(["!case"], user, nil, _http), do: Commands.casebook([], user)

  defp dispatch(["!case" | _], _user, _guild, _http),
    do:
      {:warning, "Caderno pessoal",
       "Abra uma mensagem direta com o GHOST e use !case add TEXTO ou !case list."}

  defp dispatch(["!briefing" | _], _user, _guild, _http), do: usage("!briefing")
  defp dispatch(["!hash"], _user, _guild, _http), do: usage("!hash HASH")
  defp dispatch(["!dns"], _user, _guild, _http), do: usage("!dns DOMINIO TIPO")
  defp dispatch(["!audit"], _user, _guild, _http), do: usage("!audit PACOTE")
  defp dispatch(_, _user, _guild, _http), do: :ignore

  defp split_head(text) do
    text
    |> String.trim()
    |> String.split(~r/\s+/u, parts: 2, trim: true)
  end

  defp usage(syntax), do: {:warning, "Uso do comando", "Use #{syntax}."}
end
